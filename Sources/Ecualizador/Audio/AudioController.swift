import AppKit
import CEQSupport
import CoreAudio
import Foundation
import Observation

/// Orquesta modelo ↔ motor de captura ↔ analizador.
@Observable
@MainActor
final class AudioController {
    /// `noPermission`: macOS no deja grabar el audio del sistema; no se intercepta (el sonido sigue normal).
    enum State: Equatable { case stopped, running, idle(String), failed(String), noPermission }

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
    @ObservationIgnored private var askingPermission = false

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

        // Al volver a la app (por ejemplo, tras dar el permiso en Ajustes) se reintenta sola.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.state == .noPermission else { return }
                self.retry()
            }
        }
    }

    var isRunning: Bool { state == .running }

    func resetIntegrated() { analyzer.resetIntegrated() }

    func shutdown(save: Bool = true) {
        engine.stop()
        current = nil
        if save { model.saveNow() }
    }

    // MARK: - Parámetros

    /// Apps con captura propia, en el orden de las capturas (nil = captura compartida).
    @ObservationIgnored private var tapKeys: [String?] = []

    private func pushParams() {
        var p = model.kernelParams(sampleRate: sampleRate)
        p.tapCount = Int32(tapKeys.count)
        withUnsafeMutableBytes(of: &p.tapGain) { raw in
            let g = raw.bindMemory(to: Float.self)
            for i in g.indices { g[i] = 1 }
            for (i, key) in tapKeys.prefix(g.count).enumerated() { g[i] = key.map(model.appGain) ?? 1 }
        }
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
        // Apps con volumen propio: cada una en su captura (máximo EQ_MAX_TAPS − 1, ordenadas para que la
        // configuración sea estable); el resto va junto en una captura compartida a 100 %.
        let custom = model.customVolumeKeys
        let candidates = catalog.apps.filter { custom.contains($0.key) && (model.systemWide || model.selectedApps.contains($0.key)) }
        let own = candidates.sorted { $0.key < $1.key }.prefix(Int(EQ_MAX_TAPS) - 1)
        let ownTaps = own.map { TapSpec(global: false, processes: $0.processObjects.sorted(), appKey: $0.key) }
        let ownKeys = Set(own.map(\.key))

        if model.systemWide {
            let me = catalog.ownProcessObject
            guard me != 0 else { return (nil, "No se pudo identificar el proceso propio") }
            let excluded = ([me] + own.flatMap(\.processObjects)).sorted()
            return (RoutingConfig(taps: [TapSpec(global: true, excluded: excluded)] + ownTaps, outputUID: out), "")
        }
        let shared = catalog.processObjects(for: model.selectedApps.subtracting(ownKeys))
        let taps = (shared.isEmpty ? [] : [TapSpec(global: false, processes: shared)]) + ownTaps
        guard !taps.isEmpty else { return (nil, "Elige al menos una app o «Todo el sistema»") }
        return (RoutingConfig(taps: taps, outputUID: out), "")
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
        // Sin permiso no se intercepta: el tap entregaría silencio y el audio original quedaría mudo.
        switch AudioPermission.status() {
        case .denied?:
            engine.stop()
            current = nil
            if state != .noPermission {
                state = .noPermission
                HUD.show("Ecualizador no tiene permiso de audio", icon: "exclamationmark.triangle.fill")
            }
            pushAnalyzerConfig()
            return
        case .unknown?:
            engine.stop()
            current = nil
            state = .idle("Esperando el permiso para grabar el audio del sistema…")
            if !askingPermission {
                askingPermission = true
                AudioPermission.request { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.askingPermission = false
                        self?.retry()
                    }
                }
            }
            pushAnalyzerConfig()
            return
        default:
            break
        }
        // Ganancias de cada captura antes de arrancar, para que el kernel nunca las mezcle con el orden anterior.
        tapKeys = want.taps.map(\.appKey)
        pushParams()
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
