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

enum EQMode: String, Codable { case parametric, graphic }

let graphicFrequencies: [Double] = [31, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
let maxBands = 10

/// Todo lo que define el sonido (lo que se guarda en A/B y presets).
struct EQSettings: Codable, Equatable {
    var mode: EQMode = .parametric
    var bands: [Band] = Presets.all[1].bands
    var graphicGains: [Double] = Array(repeating: 0, count: graphicFrequencies.count)
    var graphicQ: Double = 1.41
    var bass: Double = 0
    var mid: Double = 0
    var treble: Double = 0
    var preamp: Double = -3
    var range: Double = 15
    var presetID: String = "warm"
}

struct Preset: Identifiable {
    let id: String
    let name: String
    let bands: [Band]
}

enum Presets {
    static func base() -> [Band] {
        [
            Band(type: .highPass, freq: 30, gain: 0, q: 0.71, enabled: false),
            Band(type: .lowShelf, freq: 90, gain: 0, q: 0.71),
            Band(type: .peak, freq: 250, gain: 0, q: 1),
            Band(type: .peak, freq: 800, gain: 0, q: 1),
            Band(type: .peak, freq: 2500, gain: 0, q: 1),
            Band(type: .peak, freq: 6000, gain: 0, q: 1),
            Band(type: .highShelf, freq: 10000, gain: 0, q: 0.71),
            Band(type: .lowPass, freq: 18000, gain: 0, q: 0.71, enabled: false),
        ]
    }

    private static func make(_ mods: [Int: (inout Band) -> Void]) -> [Band] {
        var b = base()
        for (i, m) in mods { m(&b[i]) }
        return b
    }

    static let all: [Preset] = [
        Preset(id: "flat", name: "Plano", bands: base()),
        Preset(id: "warm", name: "Calidez + claridad", bands: make([
            1: { $0.gain = 4 }, 2: { $0.gain = -2 }, 4: { $0.gain = 2.5; $0.q = 1.4 },
            5: { $0.gain = -1.5; $0.q = 3 }, 6: { $0.gain = 3 },
        ])),
        Preset(id: "bass", name: "Más graves", bands: make([
            0: { $0.enabled = true; $0.freq = 25 }, 1: { $0.gain = 6; $0.freq = 80 }, 2: { $0.gain = -1.5 },
        ])),
        Preset(id: "voice", name: "Voz / podcast", bands: make([
            0: { $0.enabled = true; $0.freq = 80 }, 2: { $0.gain = -3 },
            4: { $0.freq = 3000; $0.gain = 3; $0.q = 1.2 }, 5: { $0.freq = 6500; $0.gain = -2.5; $0.q = 4 },
            6: { $0.gain = 1 },
        ])),
        Preset(id: "dialog", name: "Diálogos (cine y series)", bands: make([
            1: { $0.gain = -2; $0.freq = 120 }, 4: { $0.freq = 2000; $0.gain = 4; $0.q = 0.9 },
            5: { $0.freq = 4000; $0.gain = 2; $0.q = 1.2 },
        ])),
        Preset(id: "smile", name: "Loudness (curva en V)", bands: make([
            1: { $0.gain = 5 }, 3: { $0.freq = 1000; $0.gain = -2; $0.q = 0.7 }, 6: { $0.gain = 4 },
        ])),
        Preset(id: "bright", name: "Agudos brillantes", bands: make([
            5: { $0.freq = 3500; $0.gain = 1.5; $0.q = 1 }, 6: { $0.freq = 8000; $0.gain = 5 },
        ])),
        Preset(id: "soft", name: "Menos fatiga auditiva", bands: make([
            5: { $0.freq = 3200; $0.gain = -2; $0.q = 1.5 }, 6: { $0.freq = 9000; $0.gain = -4 },
        ])),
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
