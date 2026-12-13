import Foundation

enum FilterType: String, Codable, CaseIterable, Identifiable {
    case peak, lowShelf, highShelf, highPass, lowPass, notch

    var id: String { rawValue }

    var label: String {
        switch self {
        case .peak: "Campana (peak)"
        case .lowShelf: "Shelf de graves"
        case .highShelf: "Shelf de agudos"
        case .highPass: "Corte de graves (HPF)"
        case .lowPass: "Corte de agudos (LPF)"
        case .notch: "Notch (eliminar)"
        }
    }

    var short: String {
        switch self {
        case .peak: "PEAK"
        case .lowShelf: "LOW SH"
        case .highShelf: "HIGH SH"
        case .highPass: "HPF"
        case .lowPass: "LPF"
        case .notch: "NOTCH"
        }
    }

    var hasGain: Bool { self == .peak || self == .lowShelf || self == .highShelf }
}

struct Band: Codable, Identifiable, Equatable {
    var id = UUID()
    var type: FilterType
    var freq: Double
    var gain: Double
    var q: Double
    var enabled: Bool = true
}

struct FilterSpec: Equatable {
    var type: FilterType
    var freq: Double
    var gain: Double
    var q: Double
}

/// Bandas ISO del ecualizador gráfico (siempre 10).
let graphicFrequencies: [Double] = [31, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

/// Modo del ecualizador: 10 bandas fijas (con presets) o avanzado (bandas libres).
enum EQMode: String, Codable, CaseIterable, Identifiable {
    case graphic, advanced
    var id: String { rawValue }
    var label: String { self == .graphic ? "10 bandas" : "Avanzado" }
}

/// Máximo de bandas del modo avanzado (el kernel admite 24 filtros: 20 + 3 de tono).
let advancedMaxBands = 20

/// Todo lo que define el sonido (lo que se guarda en A/B y presets).
struct EQSettings: Codable, Equatable {
    var graphicGains: [Double] = Presets.warmGains
    var graphicQ: Double = 1.41
    var bass: Double = 0
    var mid: Double = 0
    var treble: Double = 0
    var preamp: Double = -3
    var range: Double = 15
    var presetID: String = "warm"
    /// Modo activo. Cada modo conserva su propia curva.
    var mode: EQMode = .graphic
    /// Bandas del modo avanzado (vacío hasta que se usa por primera vez).
    var advancedBands: [Band] = []
    /// Preset aplicado a las bandas base del modo avanzado (nil = curva propia).
    var advancedPresetID: String?

    init() {}

    // Ajustes guardados por versiones anteriores no traen `mode` ni `advancedBands`.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = EQSettings()
        graphicGains = try c.decodeIfPresent([Double].self, forKey: .graphicGains) ?? d.graphicGains
        graphicQ = try c.decodeIfPresent(Double.self, forKey: .graphicQ) ?? d.graphicQ
        bass = try c.decodeIfPresent(Double.self, forKey: .bass) ?? 0
        mid = try c.decodeIfPresent(Double.self, forKey: .mid) ?? 0
        treble = try c.decodeIfPresent(Double.self, forKey: .treble) ?? 0
        preamp = try c.decodeIfPresent(Double.self, forKey: .preamp) ?? d.preamp
        range = try c.decodeIfPresent(Double.self, forKey: .range) ?? d.range
        presetID = try c.decodeIfPresent(String.self, forKey: .presetID) ?? d.presetID
        mode = try c.decodeIfPresent(EQMode.self, forKey: .mode) ?? .graphic
        advancedBands = Array((try c.decodeIfPresent([Band].self, forKey: .advancedBands) ?? []).prefix(advancedMaxBands))
        advancedPresetID = try c.decodeIfPresent(String.self, forKey: .advancedPresetID)
    }
}

enum PresetGroup: String, CaseIterable {
    case general = "General"
    case genre = "Géneros musicales"
}

/// Preset del ecualizador: una ganancia (dB) por cada una de las 10 bandas ISO.
struct Preset: Identifiable {
    let id: String
    let name: String
    var group: PresetGroup = .general
    var desc = ""
    let gains: [Double]
}

enum Presets {
    //                            31   63  125  250  500   1k   2k   4k   8k  16k
    static let warmGains: [Double] = [3, 3.5, 2, -2, -0.5, 0, 2, 1, -0.5, 3]

    static let all: [Preset] = general + genres

    static let general: [Preset] = [
        Preset(id: "flat", name: "Plano", group: .general, desc: "Respuesta sin cambios",
               gains: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
        Preset(id: "warm", name: "Calidez + claridad", group: .general, desc: "Graves cálidos, medios limpios y agudos con aire",
               gains: [3, 3.5, 2, -2, -0.5, 0, 2, 1, -0.5, 3]),
        Preset(id: "bass", name: "Más graves", group: .general, desc: "Refuerzo de graves y sub-graves",
               gains: [6, 6, 3, -1.5, 0, 0, 0, 0, 0, 0]),
        Preset(id: "voice", name: "Voz / podcast", group: .general, desc: "Voz inteligible sin retumbe ni sibilancia",
               gains: [-6, -3, 0, -3, 0, 0.5, 2, 3, -1.5, 1]),
        Preset(id: "dialog", name: "Diálogos (cine y series)", group: .general, desc: "Diálogos claros sobre la música y los efectos",
               gains: [-2, -2, -1, 0, 0, 1, 4, 2, 0, 0]),
        Preset(id: "smile", name: "Loudness (curva en V)", group: .general, desc: "Graves y agudos realzados para volumen bajo",
               gains: [5, 5, 3, 0, -1, -2, 0, 2, 4, 4]),
        Preset(id: "bright", name: "Agudos brillantes", group: .general, desc: "Más brillo y detalle en los agudos",
               gains: [0, 0, 0, 0, 0, 0, 0.5, 1.5, 4, 5]),
        Preset(id: "soft", name: "Menos fatiga auditiva", group: .general, desc: "Agudos suavizados para escuchar largo rato",
               gains: [0, 0, 0, 0, 0, 0, -1, -2, -3, -4]),
    ]

    static let genres: [Preset] = [
        Preset(id: "g-rock", name: "Rock", group: .genre, desc: "Guitarras con ataque, bombo firme y platillos presentes",
               gains: [4, 4, 2, -1.5, -1.5, -1, 1.5, 2.5, 2, 3]),
        Preset(id: "g-pop", name: "Pop", group: .genre, desc: "Voz al frente, graves redondos y brillo",
               gains: [2, 2.5, 1.5, -1, 0, 1, 2.5, 3, 1.5, 2.5]),
        Preset(id: "g-edm", name: "Electrónica", group: .genre, desc: "Sub-bajo profundo, medios limpios y agudos aireados",
               gains: [6, 6, 3, -2, -2, -1, 0, 1, 2.5, 4]),
        Preset(id: "g-hiphop", name: "Hip-hop / Trap", group: .genre, desc: "Bajo 808 contundente y voces claras",
               gains: [7, 6.5, 3, -1, -1.5, -1, 1, 2, 0.5, 2]),
        Preset(id: "g-reggaeton", name: "Reggaetón / Urbano", group: .genre, desc: "Dembow con pegada y voz brillante",
               gains: [5, 5, 2.5, -2, -1.5, -0.5, 2, 2.5, 2, 3]),
        Preset(id: "g-regional", name: "Regional mexicano", group: .genre, desc: "Tuba y bajo sexto definidos, metales y voz al frente",
               gains: [3, 3, 1.5, -1, 0, 1, 2.5, 3, 1.5, 2]),
        Preset(id: "g-salsa", name: "Salsa / Tropical", group: .genre, desc: "Percusión viva, piano y metales brillantes",
               gains: [3, 3, 1.5, -1, 0, 1, 1.5, 2.5, 2.5, 2]),
        Preset(id: "g-rnb", name: "R&B / Soul", group: .genre, desc: "Graves cálidos y voz suave sin sibilancia",
               gains: [4, 4, 2, 1, -0.5, -1, 1, 2, -0.5, 1.5]),
        Preset(id: "g-jazz", name: "Jazz", group: .genre, desc: "Contrabajo cálido, metales naturales y platillos suaves",
               gains: [2, 2.5, 2, 1.5, 0.5, -1, 0, 1, 2, 2.5]),
        Preset(id: "g-classical", name: "Clásica", group: .genre, desc: "Respuesta natural, profundidad orquestal y aire",
               gains: [2, 1.5, 0.5, 0, 0, 0, -0.5, -1, 0.5, 2]),
        Preset(id: "g-metal", name: "Metal", group: .genre, desc: "Medios recortados, ataque en las guitarras y doble bombo",
               gains: [4, 4, 2, -2, -3, -2.5, 1, 3, 2, 2]),
        Preset(id: "g-acoustic", name: "Acústico / Folk", group: .genre, desc: "Cuerdas detalladas y voz cercana",
               gains: [1, 1, 1, -1.5, 0, 1, 1.5, 2, 2, 2.5]),
        Preset(id: "g-blues", name: "Blues", group: .genre, desc: "Medios cálidos y guitarra con cuerpo",
               gains: [2, 2, 2, 2, 1.5, 1, 1, 1.5, -0.5, 0]),
        Preset(id: "g-country", name: "Country", group: .genre, desc: "Voz y guitarras brillantes",
               gains: [1, 1, 0.5, -1, 0, 1, 2.5, 3, 2.5, 2]),
        Preset(id: "g-reggae", name: "Reggae", group: .genre, desc: "Bajo profundo y medios relajados",
               gains: [5, 5, 3, 1, -1, -2, -1, 0, 1, 1]),
        Preset(id: "g-lofi", name: "Lo-fi / Chill", group: .genre, desc: "Sonido cálido y suave para escuchar largo rato",
               gains: [2, 2, 2, 1.5, 0.5, 0, -1, -2, -2.5, -3]),
    ]
}

enum TargetMetric: String, Codable { case lufs, rms, peak }

struct LevelTarget: Identifiable {
    let id: String
    let value: Double
    let metric: TargetMetric
    let label: String
    let desc: String

    var unit: String {
        switch metric {
        case .lufs: "LUFS"
        case .rms: "dBFS"
        case .peak: "dBTP"
        }
    }

    static let all: [LevelTarget] = [
        LevelTarget(id: "l14", value: -14, metric: .lufs, label: "−14 LUFS", desc: "Spotify · YouTube"),
        LevelTarget(id: "l16", value: -16, metric: .lufs, label: "−16 LUFS", desc: "Apple Music · podcasts"),
        LevelTarget(id: "d18", value: -18, metric: .rms, label: "−18 dBFS", desc: "Referencia RMS ≈ 0 VU"),
        LevelTarget(id: "d6", value: -6, metric: .peak, label: "−6 dBFS", desc: "Headroom de pico"),
        LevelTarget(id: "l23", value: -23, metric: .lufs, label: "−23 LUFS", desc: "EBU R128 · TV"),
        LevelTarget(id: "l10", value: -10, metric: .lufs, label: "−10 LUFS", desc: "Máxima sonoridad"),
    ]
}

// MARK: - Formato

func formatFrequency(_ f: Double) -> String {
    if f >= 1000 {
        let v = f / 1000
        var s = String(format: f >= 10000 ? "%.1f" : "%.2f", v)
        while s.contains(".") && (s.hasSuffix("0") || s.hasSuffix(".")) { s.removeLast() }
        return s + " kHz"
    }
    return "\(Int(f.rounded())) Hz"
}

func formatDB(_ v: Double) -> String {
    let x = abs(v) < 0.05 ? 0 : v
    let s = String(format: "%.1f", x).replacingOccurrences(of: "-", with: "−")
    return x > 0 ? "+" + s : s
}

func formatLevel(_ v: Double) -> String {
    v <= -99 ? "−∞" : String(format: "%.1f", v).replacingOccurrences(of: "-", with: "−")
}

func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T { min(max(v, lo), hi) }
