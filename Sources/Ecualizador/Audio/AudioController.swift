import CEQSupport
import CoreAudio
import Foundation
import Observation

/// Orquesta modelo ↔ motor de captura ↔ analizador.
@Observable
@MainActor
final class AudioController {
    enum State: Equatable { case stopped, running, idle(String), failed(String) }

    private(set) var state: State = .stopped
    private(set) var sampleRate: Double = 48000
    private(set) var latencyMs: Double = 0
    private(set) var outputName = ""

    @ObservationIgnored private let model: EQModel
    @ObservationIgnored private let catalog: SourceCatalog
    @ObservationIgnored private let meters: MeterModel
    @ObservationIgnored private let kernel: OpaquePointer
    @ObservationIgnored private let engine = TapEngine()
    @ObservationIgnored private var analyzer: Analyzer!
    @ObservationIgnored private var detector: GenreDetector!
    @ObservationIgnored private var current: RoutingConfig?
    @ObservationIgnored private var pending: DispatchWorkItem?

    init(model: EQModel, catalog: SourceCatalog, meters: MeterModel) {
        self.model = model
        self.catalog = catalog
        self.meters = meters
        kernel = eq_kernel_create()!
        analyzer = Analyzer(kernel: kernel) { [weak meters] snap in
            DispatchQueue.main.async { MainActor.assumeIsolated { meters?.apply(snap) } }
        }
        analyzer.start()
        detector = GenreDetector { [weak model] d in
            DispatchQueue.main.async { MainActor.assumeIsolated { model?.applyDetection(d) } }
        }
        detector.configure(sampleRate: sampleRate)
        let det = detector!
        analyzer.setPreSink { ptr, n in det.feed(ptr, frames: n) }
        detector.setEnabled(model.autoGenre)
        model.onAutoGenreChange = { [weak self] in
            guard let self else { return }
            detector.setEnabled(self.model.autoGenre)
        }

        model.onSoundChange = { [weak self] in self?.pushParams() }
        model.onLevelChange = { [weak self] in self?.pushAnalyzerConfig() }
        model.onRoutingChange = { [weak self] in self?.scheduleReconfigure() }
        model.onResetIntegrated = { [weak self] in self?.analyzer.resetIntegrated() }
        catalog.onProcessesChange = { [weak self] in self?.scheduleReconfigure() }
        catalog.onDevicesChange = { [weak self] in self?.scheduleReconfigure() }

        pushParams()
        pushAnalyzerConfig()
        scheduleReconfigure(delay: 0.1)
    }

    var isRunning: Bool { state == .running }

    func resetIntegrated() { analyzer.resetIntegrated() }

    func shutdown(save: Bool = true) {
        engine.stop()
        current = nil
        if save { model.saveNow() }
    }

    // MARK: - Parámetros

    private func pushParams() {
        var p = model.kernelParams(sampleRate: sampleRate)
        eq_kernel_set_params(kernel, &p)
    }

    private func pushAnalyzerConfig() {
        let t = model.target
        analyzer.setConfig(.init(targetValue: t.value, metric: t.metric, autoGain: model.autoGain, running: isRunning))
    }

    // MARK: - Ruteo

    private func scheduleReconfigure(delay: Double = 0.3) {
        pending?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.reconfigure() } }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    private func desiredConfig() -> (RoutingConfig?, String) {
        guard model.engineEnabled else { return (nil, "Ecualizador apagado") }
        let out = model.outputUID.isEmpty ? catalog.defaultOutputUID : model.outputUID
        if model.systemWide {
            let own = catalog.ownProcessObject
            guard own != 0 else { return (nil, "No se pudo identificar el proceso propio") }
            return (RoutingConfig(global: true, processObjects: [], excluded: [own], outputUID: out), "")
        }
        let objs = catalog.processObjects(for: model.selectedApps)
        guard !objs.isEmpty else { return (nil, "Elige al menos una app o «Todo el sistema»") }
        return (RoutingConfig(global: false, processObjects: objs, excluded: [], outputUID: out), "")
    }

    private func reconfigure() {
        syncOutputProfile()
        let (want, reason) = desiredConfig()
        guard want != current || state == .stopped || (want != nil && state != .running) else { return }
        guard let want else {
            engine.stop()
            current = nil
            state = .idle(reason)
            pushAnalyzerConfig()
            return
        }
        do {
            try engine.start(want, kernel: kernel)
            current = want
            sampleRate = engine.sampleRate
            latencyMs = Double(engine.bufferFrames) / engine.sampleRate * 1000
            outputName = engine.outputName
            analyzer.configure(sampleRate: sampleRate)
            detector.configure(sampleRate: sampleRate)
            state = .running
        } catch {
            current = want
            state = .failed(error.localizedDescription)
        }
        pushParams()
        pushAnalyzerConfig()
    }

    /// Con «Ajustes por salida», al cambiar de bocinas a audífonos (o al revés) se carga el sonido de esa salida.
    private func syncOutputProfile() {
        let uid = model.outputUID.isEmpty ? catalog.defaultOutputUID : model.outputUID
        guard let name = catalog.outputs.first(where: { $0.uid == uid })?.name else { return }
        if model.outputDeviceChanged(uid: uid, name: name) {
            HUD.show("Sonido de \(name)", icon: "hifispeaker.and.homepod")
        }
    }

    func retry() {
        current = nil
        scheduleReconfigure(delay: 0)
    }
}
