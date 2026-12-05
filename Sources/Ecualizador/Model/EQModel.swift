import Foundation
import Observation
import CEQSupport

enum ABSlot: String, Codable { case a, b }

/// Estado editable de la app. Vive en el hilo principal.
@Observable
@MainActor
final class EQModel {
    // Sonido
    var settings = EQSettings() { didSet { if settings != oldValue { soundChanged() } } }
    var bypass = false { didSet { soundChanged() } }
    var selected = 4

    // A/B
    var ab: ABSlot = .a
    private var slotA: EQSettings?
    private var slotB: EQSettings?

    // Nivel
    var targetID = "l14" { didSet { levelChanged(); onResetIntegrated?() } }
    var autoGain = true { didSet { levelChanged() } }
    var limiter = true { didSet { soundChanged() } }
    var ceiling: Double = -1 { didSet { soundChanged() } }

    // Analizador
    var showPre = true { didSet { save() } }
    var showPost = true { didSet { save() } }
    var holdPeaks = true { didSet { save() } }

    // Ruteo
    var engineEnabled = true { didSet { routingChanged() } }
    var systemWide = true { didSet { routingChanged() } }
    var selectedApps: Set<String> = [] { didSet { routingChanged() } }
    var outputUID = "" { didSet { routingChanged() } }  // "" = salida predeterminada del sistema

    // Enlaces con el motor
    @ObservationIgnored var onSoundChange: (() -> Void)?
    @ObservationIgnored var onLevelChange: (() -> Void)?
    @ObservationIgnored var onRoutingChange: (() -> Void)?
    @ObservationIgnored var onResetIntegrated: (() -> Void)?
    @ObservationIgnored private var saveWork: DispatchWorkItem?
    @ObservationIgnored private var loading = false

    init() { load() }

    var target: LevelTarget { LevelTarget.all.first { $0.id == targetID } ?? LevelTarget.all[0] }
    var range: Double { settings.range }

    // MARK: - Vista de bandas (paramétrico o gráfico)

    var viewBands: [Band] {
        switch settings.mode {
        case .parametric:
            return settings.bands
        case .graphic:
            return graphicFrequencies.enumerated().map { i, f in
                Band(id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", i))!,
                     type: .peak, freq: f, gain: settings.graphicGains[i], q: settings.graphicQ)
            }
        }
    }

    var selectedIndex: Int { clamp(selected, 0, max(0, viewBands.count - 1)) }
    var selectedBand: Band { viewBands[selectedIndex] }
    var isGraphic: Bool { settings.mode == .graphic }

    /// Filtros que suenan (bandas activas + controles de tono).
    var activeFilters: [FilterSpec] {
        var list = viewBands.filter(\.enabled).map { FilterSpec(type: $0.type, freq: $0.freq, gain: $0.gain, q: $0.q) }
        if settings.bass != 0 { list.append(FilterSpec(type: .lowShelf, freq: 100, gain: settings.bass, q: 0.71)) }
        if settings.mid != 0 { list.append(FilterSpec(type: .peak, freq: 1000, gain: settings.mid, q: 0.7)) }
        if settings.treble != 0 { list.append(FilterSpec(type: .highShelf, freq: 10000, gain: settings.treble, q: 0.71)) }
        return list
    }

    // MARK: - Curvas para la gráfica

    nonisolated static let curveFrequencies: [Double] = (0..<240).map { 20 * pow(1000, Double($0) / 239) }

    func curve() -> [Double] {
        let coefs = activeFilters.map { Biquad.coefficients($0, sampleRate: 48000) }
        return Self.curveFrequencies.map { f in coefs.reduce(0) { $0 + Biquad.magnitudeDB($1, at: f, sampleRate: 48000) } }
    }

    func bandCurve(_ b: Band) -> [Double] {
        let c = Biquad.coefficients(FilterSpec(type: b.type, freq: b.freq, gain: b.gain, q: b.q), sampleRate: 48000)
        return Self.curveFrequencies.map { Biquad.magnitudeDB(c, at: $0, sampleRate: 48000) }
    }

    var maxBoost: Double { curve().max() ?? 0 }

    // MARK: - Edición

    func updateBand(_ i: Int, _ change: (inout Band) -> Void) {
        switch settings.mode {
        case .parametric:
            guard settings.bands.indices.contains(i) else { return }
            var b = settings.bands[i]
            change(&b)
            b.freq = clamp(b.freq, 20, 20000)
            b.gain = clamp(b.gain, -settings.range, settings.range)
            b.q = clamp(b.q, 0.1, 18)
            settings.bands[i] = b
        case .graphic:
            guard settings.graphicGains.indices.contains(i) else { return }
            var b = viewBands[i]
            change(&b)
            settings.graphicGains[i] = clamp(b.gain, -settings.range, settings.range)
            settings.graphicQ = clamp(b.q, 0.1, 18)
        }
        settings.presetID = "custom"
    }

    func setGain(_ i: Int, _ g: Double) { updateBand(i) { $0.gain = (g * 10).rounded() / 10 } }

    func addBand(freq: Double = 1000, gain: Double = 0) {
        guard settings.mode == .parametric, settings.bands.count < maxBands else { return }
        settings.bands.append(Band(type: .peak, freq: clamp(freq, 20, 20000), gain: clamp(gain, -range, range), q: 1))
        settings.presetID = "custom"
        selected = settings.bands.count - 1
    }

    func removeSelectedBand() {
        guard settings.mode == .parametric, settings.bands.count > 1 else { return }
        settings.bands.remove(at: selectedIndex)
        settings.presetID = "custom"
        selected = max(0, selectedIndex - 1)
    }

    func applyPreset(_ id: String) {
        guard let p = Presets.all.first(where: { $0.id == id }) else { return }
        var s = settings
        s.mode = .parametric
        s.bands = p.bands
        s.presetID = p.id
        settings = s
        selected = clamp(selected, 0, p.bands.count - 1)
    }

    func setMode(_ m: EQMode) {
        guard m != settings.mode else { return }
        settings.mode = m
        selected = m == .graphic ? 5 : 0
    }

    func setRange(_ r: Double) {
        var s = settings
        s.range = r
        s.bands = s.bands.map { var b = $0; b.gain = clamp(b.gain, -r, r); return b }
        s.graphicGains = s.graphicGains.map { clamp($0, -r, r) }
        settings = s
    }

    func compensatePreamp() {
        let m = maxBoost
        if m > 0.05 { settings.preamp = -((m * 10).rounded() / 10) }
    }

    func switchAB(to slot: ABSlot) {
        guard slot != ab else { return }
        if ab == .a { slotA = settings } else { slotB = settings }
        let next = (slot == .a ? slotA : slotB) ?? settings
        ab = slot
        settings = next
        selected = 0
    }

    // MARK: - Notificaciones

    private func soundChanged() { onSoundChange?(); save() }
    private func levelChanged() { onLevelChange?(); save() }
    private func routingChanged() { onRoutingChange?(); save() }

    // MARK: - Persistencia

    private struct Persisted: Codable {
        var settings: EQSettings
        var slotA: EQSettings?
        var slotB: EQSettings?
        var ab: ABSlot
        var bypass: Bool
        var targetID: String
        var autoGain: Bool
        var limiter: Bool
        var ceiling: Double
        var showPre: Bool
        var showPost: Bool
        var holdPeaks: Bool
        var engineEnabled: Bool
        var systemWide: Bool
        var selectedApps: [String]
        var outputUID: String
    }

    private static let key = "ecualizador.estado.v1"

    private func save() {
        guard !loading else { return }
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveNow() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func saveNow() {
        if ab == .a { slotA = settings } else { slotB = settings }
        let p = Persisted(settings: settings, slotA: slotA, slotB: slotB, ab: ab, bypass: bypass, targetID: targetID,
                          autoGain: autoGain, limiter: limiter, ceiling: ceiling, showPre: showPre, showPost: showPost,
                          holdPeaks: holdPeaks, engineEnabled: engineEnabled, systemWide: systemWide,
                          selectedApps: Array(selectedApps), outputUID: outputUID)
        if let data = try? JSONEncoder().encode(p) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let p = try? JSONDecoder().decode(Persisted.self, from: data) else { return }
        loading = true
        settings = p.settings
        slotA = p.slotA; slotB = p.slotB; ab = p.ab
        bypass = p.bypass; targetID = p.targetID; autoGain = p.autoGain
        limiter = p.limiter; ceiling = p.ceiling
        showPre = p.showPre; showPost = p.showPost; holdPeaks = p.holdPeaks
        engineEnabled = p.engineEnabled; systemWide = p.systemWide
        selectedApps = Set(p.selectedApps); outputUID = p.outputUID
        loading = false
    }

    // MARK: - Parámetros para el kernel

    func kernelParams(sampleRate: Double) -> eq_params {
        var p = eq_params()
        let filters = Array(activeFilters.prefix(Int(EQ_MAX_FILTERS)))
        p.count = Int32(filters.count)
        withUnsafeMutableBytes(of: &p.coef) { raw in
            let buf = raw.bindMemory(to: eq_coef.self)
            for (i, f) in filters.enumerated() { buf[i] = Biquad.coefficients(f, sampleRate: sampleRate) }
        }
        p.preamp = Float(pow(10, settings.preamp / 20))
        p.bypass = bypass ? 1 : 0
        p.limiter = limiter ? 1 : 0
        p.ceiling = Float(pow(10, ceiling / 20))
        return p
    }
}
