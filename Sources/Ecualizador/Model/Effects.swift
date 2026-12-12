import CEQSupport
import Foundation

// MARK: - Efectos de sonido (entorno acústico)

enum AcousticEnvironment: String, Codable, CaseIterable, Identifiable {
    case livingRoom, studio, club, hall, cinema, cathedral, arena, outdoor

    var id: String { rawValue }

    var label: String {
        switch self {
        case .livingRoom: "Sala de estar"
        case .studio: "Estudio"
        case .club: "Club"
        case .hall: "Sala de conciertos"
        case .cinema: "Cine"
        case .cathedral: "Catedral"
        case .arena: "Estadio"
        case .outdoor: "Anfiteatro"
        }
    }

    var icon: String {
        switch self {
        case .livingRoom: "sofa"
        case .studio: "mic"
        case .club: "music.note.house"
        case .hall: "music.quarternote.3"
        case .cinema: "film"
        case .cathedral: "building.columns"
        case .arena: "sportscourt"
        case .outdoor: "tree"
        }
    }

    var desc: String {
        switch self {
        case .livingRoom: "Habitación pequeña y cálida, reflexiones cercanas"
        case .studio: "Cuarto tratado: sólo un toque de ambiente"
        case .club: "Sala mediana con energía y graves envolventes"
        case .hall: "Auditorio amplio con cola de reverberación natural"
        case .cinema: "Sonido amplio y envolvente, como en una sala de cine"
        case .cathedral: "Espacio enorme de piedra, reverberación larga"
        case .arena: "Estadio: eco distante y gran amplitud"
        case .outdoor: "Al aire libre: ecos lejanos y poca cola"
        }
    }

    /// Tamaño (0–1), amortiguación (0–1), mezcla, pre-retardo (ms), escala de sala, reflexiones, ancho estéreo.
    var acoustics: (size: Double, damp: Double, mix: Double, predelay: Double, scale: Double, early: Double, width: Double) {
        switch self {
        case .livingRoom: (0.45, 0.65, 0.18, 6, 0.55, 0.45, 1.15)
        case .studio: (0.30, 0.75, 0.10, 4, 0.45, 0.35, 1.10)
        case .club: (0.62, 0.50, 0.24, 14, 0.90, 0.45, 1.30)
        case .hall: (0.82, 0.35, 0.28, 24, 1.30, 0.40, 1.40)
        case .cinema: (0.70, 0.45, 0.24, 18, 1.20, 0.45, 1.65)
        case .cathedral: (0.86, 0.25, 0.34, 40, 2.00, 0.30, 1.40)
        case .arena: (0.78, 0.30, 0.30, 70, 1.90, 0.25, 1.60)
        case .outdoor: (0.40, 0.30, 0.20, 60, 1.60, 0.55, 1.50)
        }
    }
}

struct SoundEffectsSettings: Codable, Equatable {
    var enabled = false
    var environment: AcousticEnvironment = .hall
    var intensity: Double = 0.5   // 0–1 (0.5 = valor del entorno)
    var width: Double = 1.4       // ancho estéreo 0.5–2
}

// MARK: - Audio espacial

enum SpatialPreset: String, CaseIterable, Identifiable {
    case front, surround, elevated, wide, intimate

    var id: String { rawValue }

    var label: String {
        switch self {
        case .front: "Escenario frontal"
        case .surround: "Envolvente"
        case .elevated: "Elevado"
        case .wide: "Sala amplia"
        case .intimate: "Íntimo"
        }
    }

    var values: (azimuth: Double, elevation: Double, depth: Double) {
        switch self {
        case .front: (30, 0, 0.25)
        case .surround: (75, 5, 0.35)
        case .elevated: (45, 30, 0.30)
        case .wide: (60, 10, 0.75)
        case .intimate: (20, -5, 0.05)
        }
    }
}

struct SpatialSettings: Codable, Equatable {
    var enabled = false
    var azimuth: Double = 45      // apertura de los altavoces virtuales: 10–90°
    var elevation: Double = 0     // altura: −30–45°
    var depth: Double = 0.3       // profundidad / distancia: 0–1
}

// MARK: - Mejoras de audio

struct EnhancementSettings: Codable, Equatable {
    var enabled = false
    var bass: Double = 0.4        // refuerzo de graves 0–1
    var clarity: Double = 0.3     // claridad / brillo 0–1
    var dialog: Double = 0        // realce de voces y diálogos 0–1
    var night: Double = 0         // compresión (modo nocturno) 0–1
}

// MARK: - Parámetros para el kernel

enum EffectsDSP {
    static func fill(_ p: inout eq_params, effects fx: SoundEffectsSettings, spatial sp: SpatialSettings,
                     enhance en: EnhancementSettings, sampleRate fs: Double) {
        p.sampleRate = fs

        // Mejoras
        p.enhance = en.enabled ? 1 : 0
        var filters: [FilterSpec] = []
        if en.bass > 0.01 {
            filters.append(FilterSpec(type: .lowShelf, freq: 80, gain: 9 * en.bass, q: 0.71))
            filters.append(FilterSpec(type: .peak, freq: 220, gain: -2 * en.bass, q: 1))  // evita embarrar
        }
        if en.clarity > 0.01 {
            filters.append(FilterSpec(type: .peak, freq: 3200, gain: 3 * en.clarity, q: 0.9))
            filters.append(FilterSpec(type: .highShelf, freq: 9000, gain: 6 * en.clarity, q: 0.71))
        }
        p.enCount = Int32(filters.count)
        withUnsafeMutableBytes(of: &p.enCoef) { raw in
            let buf = raw.bindMemory(to: eq_coef.self)
            for (i, f) in filters.prefix(4).enumerated() { buf[i] = Biquad.coefficients(f, sampleRate: fs) }
        }
        p.dialog = en.dialog > 0.01 ? 1 : 0
        p.dialogCoef = Biquad.coefficients(FilterSpec(type: .peak, freq: 2500, gain: 7 * en.dialog, q: 0.8), sampleRate: fs)
        p.dialogSide = Float(pow(10, -6 * en.dialog / 20))
        p.comp = en.night > 0.01 ? 1 : 0
        p.compThresh = Float(-10 - 24 * en.night)
        p.compRatio = Float(1.5 + 3.5 * en.night)
        p.compMakeup = Float(10 * en.night * (1 - 1 / Double(p.compRatio)))

        // Audio espacial: modelo de sombra de cabeza de Brown–Duda + ITD de Woodworth.
        p.spatial = sp.enabled ? 1 : 0
        let a = 0.0875, c = 343.0
        let th = sp.azimuth * .pi / 180
        p.spItd = Float(a / c * (th + sin(th)) * fs)
        func shadow(_ angle: Double) -> (Float, Float, Float) {
            let alpha = 1.05 + 0.95 * cos(angle / 150 * .pi)
            let w0 = c / a, k = 2 * fs
            let d = 2 * w0 + k
            return (Float((2 * w0 + alpha * k) / d), Float((2 * w0 - alpha * k) / d), Float((2 * w0 - k) / d))
        }
        (p.spIpsiB0, p.spIpsiB1, p.spIpsiA1) = shadow(90 - sp.azimuth)
        (p.spContraB0, p.spContraB1, p.spContraA1) = shadow(90 + sp.azimuth)
        let e = sp.elevation
        let notch = FilterSpec(type: .peak, freq: clamp(7000 + 80 * e, 4000, 11000), gain: -8, q: 4)  // primer notch de la pinna
        let height = FilterSpec(type: .peak, freq: 8000, gain: e > 0 ? e / 45 * 6 : e / 30 * 2, q: 1.5)  // banda direccional "arriba"
        let air = FilterSpec(type: .highShelf, freq: 7000, gain: -6 * sp.depth, q: 0.71)  // absorción del aire
        p.spCoef = (Biquad.coefficients(notch, sampleRate: fs), Biquad.coefficients(height, sampleRate: fs),
                    Biquad.coefficients(air, sampleRate: fs))
        let levelFix = pow(10, (2.8 - 4.6 * (sp.azimuth - 10) / 80) / 20)  // nivela el volumen según la apertura
        p.spGain = Float(0.62 / (1 + 0.8 * sp.depth) * levelFix)
        p.spEarly = Float(0.12 + 0.45 * sp.depth)
        p.spErScale = Float(fs / 1000 * (0.6 + 1.6 * sp.depth))

        // Efectos de sonido: entorno acústico.
        p.surround = fx.enabled ? 1 : 0
        let env = fx.environment.acoustics
        let amt = clamp(fx.intensity * 2, 0, 2)          // 1 = valores del entorno
        let mix = clamp(env.mix * amt, 0, 0.8)
        p.rvFeedback = Float(env.size * 0.28 + 0.7)
        p.rvDamp = Float(env.damp * 0.4)
        p.rvWet = Float(mix * 2.2)
        p.rvDry = Float(1 - mix * 0.45)
        p.rvWidth = 1
        p.rvScale = Float(env.scale)
        p.rvPredelay = Float(env.predelay / 1000 * fs)
        p.rvEarly = Float(env.early * mix * 0.9)
        p.stWidth = Float(fx.width)
    }
}
