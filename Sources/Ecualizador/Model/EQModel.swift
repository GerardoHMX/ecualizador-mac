import Foundation
import Observation
import CEQSupport

enum ABSlot: String, Codable { case a, b }

/// Tema de la interfaz.
enum AppTheme: String, Codable, CaseIterable, Identifiable {
    case dark, light, system
    var id: String { rawValue }
    var label: String {
        switch self {
        case .dark: "Oscuro"
        case .light: "Claro"
        case .system: "Automático (como macOS)"
        }
    }
}

/// Sonido que recuerda cada dispositivo de salida cuando «Ajustes por salida» está activo.
struct DeviceProfile: Codable, Equatable {
    var name: String
    var settings: EQSettings
    var eqEnabled: Bool
    var autoGenre: Bool
    var effects: SoundEffectsSettings
    var spatial: SpatialSettings
    var enhance: EnhancementSettings
}

/// Estado editable de la app. Vive en el hilo principal.
@Observable
@MainActor
final class EQModel {
    // Sonido
    var settings = EQSettings() { didSet { if settings != oldValue { soundChanged() } } }
    var bypass = false { didSet { soundChanged() } }
    var selected = 5

    // Los cuatro bloques de sonido, independientes entre sí
    var eqEnabled = true { didSet { soundChanged() } }
    var effects = SoundEffectsSettings() { didSet { if effects != oldValue { soundChanged() } } }
    var spatial = SpatialSettings() { didSet { if spatial != oldValue { soundChanged() } } }
    var enhance = EnhancementSettings() { didSet { if enhance != oldValue { soundChanged() } } }

    // Ecualizador automático según la música que suena
    var autoGenre = false { didSet { if autoGenre != oldValue { detected = nil; onAutoGenreChange?(); save() } } }
    var detected: GenreDetection?

    // Volumen general de la fuente interceptada: 0–1 normal, 1–2 refuerzo (hasta +12 dB)
    var volume: Double = 1 { didSet { if volume != oldValue { soundChanged() } } }
    var muted = false { didSet { soundChanged() } }
    /// Balance: −1 = sólo izquierda · 0 = centro · +1 = sólo derecha.
    var balance: Double = 0 { didSet { if balance != oldValue { soundChanged() } } }

    // Volumen por app (clave = bundle ID de la app). Sin entrada = 100 %.
    private(set) var appVolumes: [String: Double] = [:]
    private(set) var appMuted: Set<String> = []

    // A/B
    var ab: ABSlot = .a
    private var slotA: EQSettings?
    private var slotB: EQSettings?

    // Nivel
    var targetID = "l14" { didSet { levelChanged(); onResetIntegrated?() } }
    /// «Igualar sonoridad»: apagado por defecto.
    var autoGain = false { didSet { levelChanged() } }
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

    // Automatización
    /// Cada dispositivo de salida recuerda su propio sonido y se aplica al cambiar de salida.
    var perDeviceProfiles = false {
        didSet {
            guard perDeviceProfiles != oldValue else { return }
            if perDeviceProfiles { storeActiveProfile() }
            save()
        }
    }
    private(set) var activeDeviceUID = ""
    private(set) var activeDeviceName = ""
    private(set) var deviceProfiles: [String: DeviceProfile] = [:]
    var hotkeysEnabled = true { didSet { if hotkeysEnabled != oldValue { onHotkeysChange?(); save() } } }
    /// Al abrir la app, quedarse sólo en la barra de menús (útil con «Abrir al iniciar sesión»).
    var startHidden = false { didSet { save() } }
    /// Al cerrar la ventana, quitar el ícono del Dock: la app sigue funcionando en la barra de menús.
    var hideDockWhenClosed = true { didSet { if hideDockWhenClosed != oldValue { onDockPolicyChange?(); save() } } }

    // Apariencia
    var theme: AppTheme = .dark { didSet { if theme != oldValue { onAppearanceChange?(); save() } } }
    /// Ventana translúcida: como la Terminal, el fondo deja ver lo que hay detrás; el texto queda opaco.
    var translucent = false { didSet { if translucent != oldValue { onAppearanceChange?(); save() } } }
    /// Opacidad del fondo de la ventana translúcida (0.3–0.95).
    var windowOpacity: Double = 0.8 { didSet { if windowOpacity != oldValue { save() } } }
    /// Paneles, barra superior y gráfica: con la ventana translúcida son sólo un tinte sobre el fondo
    /// (las capas transparentes se acumulan: fondo 80 % + panel 90 % ≈ 98 % opaco, que ya no se nota).
    var surfaceOpacity: Double { translucent ? 0.35 : 1 }

    // Enlaces con el motor
    @ObservationIgnored var onSoundChange: (() -> Void)?
    @ObservationIgnored var onLevelChange: (() -> Void)?
    @ObservationIgnored var onRoutingChange: (() -> Void)?
    @ObservationIgnored var onResetIntegrated: (() -> Void)?
    @ObservationIgnored var onAutoGenreChange: (() -> Void)?
    @ObservationIgnored var onHotkeysChange: (() -> Void)?
    @ObservationIgnored var onDockPolicyChange: (() -> Void)?
    @ObservationIgnored var onAppearanceChange: (() -> Void)?
    @ObservationIgnored private var saveWork: DispatchWorkItem?
    @ObservationIgnored private var loading = false

    init() { load() }

    var target: LevelTarget { LevelTarget.all.first { $0.id == targetID } ?? LevelTarget.all[0] }
    var range: Double { settings.range }

    // MARK: - Bandas (10 bandas ISO o modo avanzado)

    var isAdvanced: Bool { settings.mode == .advanced }

    /// 10 bandas ISO con Q global, a partir de las ganancias del modo gráfico.
    private var graphicBands: [Band] {
        graphicFrequencies.enumerated().map { i, f in
            Band(id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", i))!,
                 type: .peak, freq: f, gain: settings.graphicGains[i], q: settings.graphicQ)
        }
    }

    /// Bandas del modo activo (lo que muestran la gráfica, la tira y el detalle).
    var viewBands: [Band] {
        isAdvanced && !settings.advancedBands.isEmpty ? settings.advancedBands : graphicBands
    }

    var selectedIndex: Int { clamp(selected, 0, max(viewBands.count - 1, 0)) }
    var selectedBand: Band { viewBands[selectedIndex] }
    var canAddBand: Bool { isAdvanced && settings.advancedBands.count < advancedMaxBands }

    /// Filtros que suenan (bandas activas + controles de tono).
    var activeFilters: [FilterSpec] {
        guard eqEnabled else { return [] }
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
        var s = settings
        if isAdvanced {
            guard s.advancedBands.indices.contains(i) else { return }
            let wasBase = Self.isBaseBand(s.advancedBands[i])
            var b = s.advancedBands[i]
            change(&b)
            b.freq = clamp(b.freq, 20, 20000)
            b.gain = clamp(b.gain, -s.range, s.range)
            b.q = clamp(b.q, 0.1, 18)
            s.advancedBands[i] = b
            // Las bandas base las ajusta el preset; las que agregaste no lo afectan.
            guard wasBase else { settings = s; return }
            s.advancedPresetID = nil
        } else {
            guard s.graphicGains.indices.contains(i) else { return }
            var b = viewBands[i]
            change(&b)
            s.graphicGains[i] = clamp(b.gain, -s.range, s.range)
            s.graphicQ = clamp(b.q, 0.1, 18)
            s.presetID = "custom"
        }
        settings = s
        autoGenre = false
    }

    /// Banda base del modo avanzado: campana en una de las 10 frecuencias ISO. Los presets (y el
    /// automático) ajustan éstas y respetan las bandas que agregaste.
    nonisolated static func isBaseBand(_ b: Band) -> Bool {
        b.type == .peak && graphicFrequencies.contains { abs($0 - b.freq) < 0.5 }
    }

    func resetGains() {
        var s = settings
        if isAdvanced {
            for k in s.advancedBands.indices { s.advancedBands[k].gain = 0 }
        } else {
            s.graphicGains = Array(repeating: 0, count: graphicFrequencies.count)
            s.presetID = "flat"
        }
        settings = s
        autoGenre = false
    }

    // MARK: - Modo avanzado

    /// Cambia de modo. La primera vez, el avanzado arranca con la curva de 10 bandas (suena igual).
    func setMode(_ mode: EQMode) {
        guard mode != settings.mode else { return }
        var s = settings
        if mode == .advanced {
            if s.advancedBands.isEmpty {
                s.advancedBands = graphicBands.map { var b = $0; b.id = UUID(); return b }
                s.advancedPresetID = s.presetID == "custom" ? nil : s.presetID
            }
        }
        s.mode = mode
        settings = s
        selected = min(selected, max(viewBands.count - 1, 0))
        eqEnabled = true
    }

    /// Reemplaza las bandas avanzadas por la curva actual de 10 bandas.
    func copyGraphicToAdvanced() {
        var s = settings
        s.advancedBands = graphicBands.map { var b = $0; b.id = UUID(); return b }
        s.advancedPresetID = s.presetID == "custom" ? nil : s.presetID
        settings = s
        selected = 0
    }

    /// Agrega una banda (campana) en la frecuencia indicada, o en el hueco más grande entre las existentes.
    func addBand(freq: Double? = nil, gain: Double = 0) {
        guard canAddBand else { return }
        var s = settings
        let f = freq ?? Self.widestGap(in: s.advancedBands.map(\.freq))
        s.advancedBands.append(Band(type: .peak, freq: clamp(f, 20, 20000), gain: clamp(gain, -s.range, s.range), q: 1.41))
        s.advancedBands.sort { $0.freq < $1.freq }
        let newIndex = s.advancedBands.firstIndex { abs($0.freq - clamp(f, 20, 20000)) < 0.01 } ?? 0
        settings = s
        selected = newIndex
    }

    func removeBand(_ i: Int) {
        guard isAdvanced, settings.advancedBands.count > 1, settings.advancedBands.indices.contains(i) else { return }
        var s = settings
        s.advancedBands.remove(at: i)
        settings = s
        selected = min(i, s.advancedBands.count - 1)
    }

    /// Reordena por frecuencia (al soltar un punto arrastrado) y conserva la selección.
    func sortAdvancedBands() {
        guard isAdvanced else { return }
        let id = selectedBand.id
        var s = settings
        s.advancedBands.sort { $0.freq < $1.freq }
        guard s != settings else { return }
        settings = s
        selected = s.advancedBands.firstIndex { $0.id == id } ?? selected
    }

    /// Centro (en escala logarítmica) del mayor hueco entre 20 Hz y 20 kHz.
    private static func widestGap(in freqs: [Double]) -> Double {
        let pts = ([20.0] + freqs.sorted() + [20000]).map(log10)
        var best = (width: 0.0, center: 3.0)
        for k in 0..<(pts.count - 1) where pts[k + 1] - pts[k] > best.width {
            best = (pts[k + 1] - pts[k], (pts[k] + pts[k + 1]) / 2)
        }
        return pow(10, best.center)
    }

    /// Resultado del detector automático.
    func applyDetection(_ d: GenreDetection) {
        guard autoGenre else { return }
        detected = d
        let current = isAdvanced ? settings.advancedPresetID : settings.presetID
        if current != d.presetID { applyPreset(d.presetID, automatic: true) }
    }

    /// Restablece todo el sonido a los valores de fábrica. Conserva el ruteo (apps, todo el sistema, salida)
    /// y no toca «Igualar sonoridad» ni el limitador (ni su techo).
    func resetAll() {
        settings = EQSettings()
        slotA = nil; slotB = nil; ab = .a
        bypass = false
        selected = 5
        eqEnabled = true
        autoGenre = false
        effects = SoundEffectsSettings()
        spatial = SpatialSettings()
        enhance = EnhancementSettings()
        volume = 1; muted = false; balance = 0
        resetAppVolumes()
        targetID = "l14"
        showPre = true; showPost = true; holdPeaks = true
        engineEnabled = true
        onResetIntegrated?()
    }

    func setGain(_ i: Int, _ g: Double) { updateBand(i) { $0.gain = (g * 10).rounded() / 10 } }

    /// `automatic`: lo aplica el detector; si lo elige la persona, se apaga el modo automático.
    func applyPreset(_ id: String, automatic: Bool = false) {
        guard let p = Presets.all.first(where: { $0.id == id }) else { return }
        if !automatic { autoGenre = false }
        var s = settings
        s.graphicGains = p.gains.map { clamp($0, -s.range, s.range) }
        s.presetID = p.id
        if s.mode == .advanced {
            // Modo avanzado: el preset va a las 10 bandas base; las que agregaste no se tocan.
            Self.applyToBaseBands(p.gains, in: &s)
            s.advancedPresetID = p.id
        }
        settings = s
        selected = min(selected, max(viewBands.count - 1, 0))
        eqEnabled = true
    }

    /// Pone las ganancias del preset en las bandas base. Si falta alguna (la moviste o la borraste)
    /// y hay lugar, la vuelve a crear para que el preset se escuche completo.
    private static func applyToBaseBands(_ gains: [Double], in s: inout EQSettings) {
        for (k, f) in graphicFrequencies.enumerated() {
            let g = clamp(gains[k], -s.range, s.range)
            if let i = s.advancedBands.firstIndex(where: { isBaseBand($0) && abs($0.freq - f) < 0.5 }) {
                s.advancedBands[i].gain = g
            } else if s.advancedBands.count < advancedMaxBands {
                s.advancedBands.append(Band(type: .peak, freq: f, gain: g, q: s.graphicQ))
            }
        }
        s.advancedBands.sort { $0.freq < $1.freq }
    }

    func setRange(_ r: Double) {
        var s = settings
        s.range = r
        s.graphicGains = s.graphicGains.map { clamp($0, -r, r) }
        for k in s.advancedBands.indices { s.advancedBands[k].gain = clamp(s.advancedBands[k].gain, -r, r) }
        settings = s
    }

    func setEnvironment(_ e: AcousticEnvironment) {
        var fx = effects
        fx.environment = e
        fx.width = e.acoustics.width
        fx.enabled = true
        effects = fx
    }

    func applySpatialPreset(_ sp: SpatialPreset) {
        let v = sp.values
        var s = spatial
        s.azimuth = v.azimuth; s.elevation = v.elevation; s.depth = v.depth
        s.enabled = true
        spatial = s
    }

    func matchesSpatialPreset(_ sp: SpatialPreset) -> Bool {
        let v = sp.values
        return abs(spatial.azimuth - v.azimuth) < 0.5 && abs(spatial.elevation - v.elevation) < 0.5 && abs(spatial.depth - v.depth) < 0.005
    }

    // MARK: - Ajustes por dispositivo de salida

    var presetName: String {
        if isAdvanced {
            if let id = settings.advancedPresetID, let p = Presets.all.first(where: { $0.id == id }) { return "\(p.name) · avanzado" }
            return "Avanzado · \(settings.advancedBands.count) bandas"
        }
        return settings.presetID == "custom" ? "Personalizado" : (Presets.all.first { $0.id == settings.presetID }?.name ?? "Personalizado")
    }

    /// Avisa que la salida efectiva cambió. Devuelve `true` si se cargó el sonido guardado de esa salida.
    @discardableResult
    func outputDeviceChanged(uid: String, name: String) -> Bool {
        guard !uid.isEmpty else { return false }
        guard uid != activeDeviceUID else {
            if !name.isEmpty, name != activeDeviceName { activeDeviceName = name; storeActiveProfile() }
            return false
        }
        if perDeviceProfiles { storeActiveProfile() }
        activeDeviceUID = uid
        if !name.isEmpty { activeDeviceName = name }
        var applied = false
        if perDeviceProfiles {
            if let p = deviceProfiles[uid] {
                apply(p)
                applied = true
            } else {
                storeActiveProfile()
            }
        }
        save()
        return applied
    }

    /// Borra lo guardado de las otras salidas; la actual conserva su sonido.
    func forgetOtherDevices() {
        deviceProfiles = deviceProfiles.filter { $0.key == activeDeviceUID }
        save()
    }

    private func storeActiveProfile() {
        guard perDeviceProfiles, !activeDeviceUID.isEmpty else { return }
        deviceProfiles[activeDeviceUID] = DeviceProfile(name: activeDeviceName, settings: settings, eqEnabled: eqEnabled,
                                                        autoGenre: autoGenre, effects: effects, spatial: spatial, enhance: enhance)
    }

    private func apply(_ p: DeviceProfile) {
        settings = Self.migrated(p.settings)
        eqEnabled = p.eqEnabled
        effects = p.effects
        spatial = p.spatial
        enhance = p.enhance
        autoGenre = p.autoGenre
    }

    /// Siguiente/anterior preset (atajos de teclado).
    func stepPreset(_ delta: Int) {
        let all = Presets.all
        let i = all.firstIndex { $0.id == settings.presetID } ?? (delta > 0 ? -1 : 0)
        applyPreset(all[(i + delta + all.count) % all.count].id)
    }

    static let maxVolume = 2.0
    /// Refuerzo máximo sobre 100 %, en dB (200 % = +12 dB).
    static let boostDB = 12.0

    var isBoosted: Bool { !muted && volume > 1.005 }

    /// Ganancia lineal del volumen: 0 % = silencio, curva de 40 dB hasta 100 % para que el control
    /// se sienta natural; de 100 % a 200 % sube hasta +12 dB.
    var volumeGain: Float {
        guard !muted, volume > 0.001 else { return 0 }
        if volume <= 1 { return Float(pow(10, (volume - 1) * 40 / 20)) }
        return Float(pow(10, (min(volume, Self.maxVolume) - 1) * Self.boostDB / 20))
    }

    var volumeText: String { muted ? "Mudo" : "\(Int((volume * 100).rounded())) %" }

    var balanceText: String {
        let pct = Int((abs(balance) * 100).rounded())
        if pct == 0 { return "Centro" }
        return balance < 0 ? "I \(pct) %" : "D \(pct) %"
    }

    // MARK: - Volumen por app

    func appVolume(_ key: String) -> Double { appVolumes[key] ?? 1 }
    func isAppMuted(_ key: String) -> Bool { appMuted.contains(key) }
    /// La app necesita su propia captura (volumen distinto de 100 % o silenciada).
    func hasCustomVolume(_ key: String) -> Bool { appMuted.contains(key) || abs(appVolume(key) - 1) > 0.004 }
    var customVolumeKeys: Set<String> { Set(appVolumes.keys).union(appMuted).filter(hasCustomVolume) }

    /// Ganancia lineal de una app: misma curva que el volumen general hasta 100 %.
    func appGain(_ key: String) -> Float {
        let v = appVolume(key)
        guard !appMuted.contains(key), v > 0.001 else { return 0 }
        return Float(pow(10, (min(v, 1) - 1) * 40 / 20))
    }

    func setAppVolume(_ key: String, _ v: Double) {
        let before = customVolumeKeys
        let value = clamp(v, 0, 1)
        if abs(value - 1) < 0.004 { appVolumes[key] = nil } else { appVolumes[key] = value }
        if value > 0.001 { appMuted.remove(key) }
        appVolumeChanged(before)
    }

    func toggleAppMute(_ key: String) {
        let before = customVolumeKeys
        if appMuted.contains(key) { appMuted.remove(key) } else { appMuted.insert(key) }
        appVolumeChanged(before)
    }

    func resetAppVolumes() {
        let before = customVolumeKeys
        appVolumes = [:]; appMuted = []
        appVolumeChanged(before)
    }

    /// Cambiar sólo el nivel actualiza las ganancias al instante; si una app entra o sale de
    /// «volumen propio», hay que rehacer las capturas.
    private func appVolumeChanged(_ before: Set<String>) {
        if customVolumeKeys != before { routingChanged() }
        soundChanged()
    }

    /// Volumen con atajos: pasos de 5 %, con un tope suave en 100 % antes de entrar al refuerzo.
    func stepVolume(_ delta: Double) {
        if muted { muted = false }
        var v = ((volume + delta) * 20).rounded() / 20
        if (volume < 1 && v > 1) || (volume > 1 && v < 1) { v = 1 }
        volume = clamp(v, 0, Self.maxVolume)
    }

    func compensatePreamp() {
        let m = maxBoost
        if m > 0.05 { settings.preamp = -((m * 10).rounded() / 10) }
    }

    /// Alterna entre los ajustes A y B (atajo ⌃⌥⌘C).
    func toggleAB() { switchAB(to: ab == .a ? .b : .a) }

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
        var eqEnabled: Bool?
        var effects: SoundEffectsSettings?
        var spatial: SpatialSettings?
        var enhance: EnhancementSettings?
        var volume: Double?
        var muted: Bool?
        var balance: Double?
        var appVolumes: [String: Double]?
        var appMuted: [String]?
        /// 2 = «Igualar sonoridad» ya pasó a estar apagado por defecto.
        var schema: Int?
        var autoGenre: Bool?
        var perDeviceProfiles: Bool?
        var activeDeviceUID: String?
        var activeDeviceName: String?
        var deviceProfiles: [String: DeviceProfile]?
        var hotkeysEnabled: Bool?
        var startHidden: Bool?
        var hideDockWhenClosed: Bool?
        var theme: AppTheme?
        var translucent: Bool?
        var windowOpacity: Double?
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
        storeActiveProfile()
        let p = Persisted(settings: settings, slotA: slotA, slotB: slotB, ab: ab, bypass: bypass, targetID: targetID,
                          autoGain: autoGain, limiter: limiter, ceiling: ceiling, showPre: showPre, showPost: showPost,
                          holdPeaks: holdPeaks, engineEnabled: engineEnabled, systemWide: systemWide,
                          selectedApps: Array(selectedApps), outputUID: outputUID,
                          eqEnabled: eqEnabled, effects: effects, spatial: spatial, enhance: enhance,
                          volume: volume, muted: muted, balance: balance,
                          appVolumes: appVolumes, appMuted: Array(appMuted), schema: 2, autoGenre: autoGenre,
                          perDeviceProfiles: perDeviceProfiles, activeDeviceUID: activeDeviceUID, activeDeviceName: activeDeviceName,
                          deviceProfiles: deviceProfiles, hotkeysEnabled: hotkeysEnabled, startHidden: startHidden,
                          hideDockWhenClosed: hideDockWhenClosed, theme: theme, translucent: translucent,
                          windowOpacity: windowOpacity)
        if let data = try? JSONEncoder().encode(p) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let p = try? JSONDecoder().decode(Persisted.self, from: data) else { return }
        loading = true
        settings = Self.migrated(p.settings)
        slotA = p.slotA.map(Self.migrated); slotB = p.slotB.map(Self.migrated); ab = p.ab
        bypass = p.bypass; targetID = p.targetID
        // Antes venía encendido por defecto: al actualizar se apaga una vez; después se respeta lo que elijas.
        autoGain = (p.schema ?? 1) >= 2 ? p.autoGain : false
        limiter = p.limiter; ceiling = p.ceiling
        showPre = p.showPre; showPost = p.showPost; holdPeaks = p.holdPeaks
        engineEnabled = p.engineEnabled; systemWide = p.systemWide
        selectedApps = Set(p.selectedApps); outputUID = p.outputUID
        eqEnabled = p.eqEnabled ?? true
        effects = p.effects ?? SoundEffectsSettings()
        spatial = p.spatial ?? SpatialSettings()
        enhance = p.enhance ?? EnhancementSettings()
        volume = p.volume ?? 1
        muted = p.muted ?? false
        balance = p.balance ?? 0
        appVolumes = p.appVolumes ?? [:]
        appMuted = Set(p.appMuted ?? [])
        autoGenre = p.autoGenre ?? false
        perDeviceProfiles = p.perDeviceProfiles ?? false
        activeDeviceUID = p.activeDeviceUID ?? ""
        activeDeviceName = p.activeDeviceName ?? ""
        deviceProfiles = p.deviceProfiles ?? [:]
        hotkeysEnabled = p.hotkeysEnabled ?? true
        startHidden = p.startHidden ?? false
        hideDockWhenClosed = p.hideDockWhenClosed ?? true
        theme = p.theme ?? .dark
        translucent = p.translucent ?? false
        windowOpacity = p.windowOpacity ?? 0.8
        loading = false
    }

    /// Ajustes guardados por versiones con modo paramétrico: si venían de un preset, se usan sus 10 ganancias.
    private static func migrated(_ s: EQSettings) -> EQSettings {
        var s = s
        if s.graphicGains.count != graphicFrequencies.count {
            s.graphicGains = Array(repeating: 0, count: graphicFrequencies.count)
        }
        if let p = Presets.all.first(where: { $0.id == s.presetID }) {
            s.graphicGains = p.gains.map { clamp($0, -s.range, s.range) }
        }
        if s.mode == .advanced && s.advancedBands.isEmpty { s.mode = .graphic }
        return s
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
        p.eqEnabled = eqEnabled ? 1 : 0
        p.volume = volumeGain
        p.balance = Float(balance)
        EffectsDSP.fill(&p, effects: effects, spatial: spatial, enhance: enhance, sampleRate: sampleRate)
        return p
    }
}
