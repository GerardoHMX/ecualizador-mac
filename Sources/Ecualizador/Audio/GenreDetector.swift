import AVFoundation
import Foundation
import SoundAnalysis

/// Resultado de la detección automática del tipo de música.
struct GenreDetection: Equatable {
    var presetID: String        // preset a aplicar
    var label: String           // lo que se muestra: "Jazz", "Habla / diálogos"…
    var reason: String          // pistas: "saxofón, contrabajo"
    var ranking = ""            // los mejores candidatos con su puntuación (diagnóstico)
}

/// Estima el tempo (BPM) y qué tan marcado es el pulso a partir de los golpes en los graves.
struct TempoTracker {
    private let hop: Int                     // muestras por paso de 10 ms
    private var n = 0
    private var prevE: Float = 0
    private var lp1: Float = 0, lp2: Float = 0, env: Float = 0, env2: Float = 0
    private let lpCoef: Float, envCoef: Float
    private var onsets = [Float](repeating: 0, count: 600)  // 6 s
    private var pos = 0, filled = 0

    init(sampleRate sr: Double) {
        hop = max(1, Int(sr / 100))
        lpCoef = Float(1 - exp(-2 * Double.pi * 150 / sr))
        envCoef = Float(1 - exp(-2 * Double.pi * 12 / sr))  // envolvente sin el rizado de las notas graves
    }

    mutating func process(_ x: Float) {
        lp1 += lpCoef * (x - lp1)
        lp2 += lpCoef * (lp1 - lp2)
        env += envCoef * (lp2 * lp2 - env)
        env2 += envCoef * (env - env2)
        n += 1
        guard n >= hop else { return }
        let e = log10(1e-9 + env2)
        onsets[pos] = max(0, e - prevE - 0.01)  // sólo subidas claras (> 0.1 dB por paso)
        prevE = e
        pos = (pos + 1) % onsets.count
        filled = min(filled + 1, onsets.count)
        n = 0
    }

    /// (bpm entre 70 y 145, fuerza del pulso 0–1). nil si aún no hay suficiente audio.
    func estimate() -> (bpm: Double, strength: Double)? {
        guard filled >= 300 else { return nil }
        let count = filled
        var x = [Float](repeating: 0, count: count)
        for i in 0..<count { x[i] = onsets[(pos - count + i + onsets.count * 2) % onsets.count] }
        let mean = x.reduce(0, +) / Float(count)
        guard mean > 0.005 else { return (110, 0) }  // sin golpes (sonido sostenido): no hay pulso
        for i in 0..<count { x[i] -= mean }
        var ac0: Float = 0
        for v in x { ac0 += v * v }
        guard ac0 > 1e-9 else { return nil }
        var best = (lag: 0, score: Float(-1), raw: Float(0))
        for lag in 30...110 {  // 200 – 55 BPM
            var a: Float = 0
            for i in 0..<(count - lag) { a += x[i] * x[i + lag] }
            a /= ac0
            let bpm = 6000 / Double(lag)
            let w = Float(exp(-pow(log2(bpm / 110), 2) / (2 * 0.6 * 0.6)))  // preferencia suave por ~110 BPM
            if a * w > best.score { best = (lag, a * w, a) }
        }
        guard best.lag > 0 else { return nil }
        var bpm = 6000 / Double(best.lag)
        while bpm > 145 { bpm /= 2 }
        while bpm < 70 { bpm *= 2 }
        return (bpm, Double(max(0, min(1, best.raw))))
    }
}

/// Escucha el audio interceptado y deduce el tipo de música con el clasificador de sonidos de macOS
/// (instrumentos, voz, rap…) más el balance de graves y agudos. Todo se procesa en el equipo.
final class GenreDetector: NSObject, SNResultsObserving {
    private let queue = DispatchQueue(label: "ecualizador.genero", qos: .utility)
    private var streamAnalyzer: SNAudioStreamAnalyzer?
    private var format: AVAudioFormat?
    private var framePos: AVAudioFramePosition = 0
    private var enabled = false
    private let enabledLock = NSLock()
    private let onResult: (GenreDetection) -> Void

    // Evidencia acumulada (media móvil exponencial, ~10 s)
    private var scores: [String: Double] = [:]
    private var lowRatio = 0.0, highRatio = 0.0
    private var lpState: Float = 0, lpState2: Float = 0, hpPrev: Float = 0, hpState: Float = 0
    private var tempo = TempoTracker(sampleRate: 48000)
    private var tempoEstimate: (bpm: Double, strength: Double)?
    private var lpCoef: Float = 0, hpCoef: Float = 0

    // Histéresis
    private var current: GenreDetection?
    private var candidate: String?
    private var candidateCount = 0
    private var lastChange = Date.distantPast

    init(onResult: @escaping (GenreDetection) -> Void) {
        self.onResult = onResult
    }

    func setEnabled(_ on: Bool) {
        enabledLock.lock(); enabled = on; enabledLock.unlock()
        queue.async { [self] in
            if !on { reset() }
        }
    }

    private var isEnabled: Bool { enabledLock.lock(); defer { enabledLock.unlock() }; return enabled }

    func configure(sampleRate sr: Double) {
        queue.async { [self] in
            guard let f = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1) else { return }
            format = f
            let a = SNAudioStreamAnalyzer(format: f)
            if let req = try? SNClassifySoundRequest(classifierIdentifier: .version1) {
                req.overlapFactor = 0.5
                try? a.add(req, withObserver: self)
            }
            streamAnalyzer = a
            framePos = 0
            lpCoef = Float(1 - exp(-2 * Double.pi * 80 / sr))     // sub-bajo < 80 Hz (dos polos)
            tempo = TempoTracker(sampleRate: sr)
            hpCoef = Float(exp(-2 * Double.pi * 4000 / sr))       // agudos > 4 kHz
        }
    }

    /// Audio estéreo intercalado (se llama desde la cola del analizador; copia los datos).
    func feed(_ interleaved: UnsafePointer<Float>, frames: Int) {
        guard frames > 0, isEnabled else { return }
        var mono = [Float](repeating: 0, count: frames)
        var energy: Float = 0
        for i in 0..<frames {
            let v = 0.5 * (interleaved[2 * i] + interleaved[2 * i + 1])
            mono[i] = v
            energy += v * v
        }
        guard energy / Float(frames) > 1e-7 else { return }  // silencio (< −70 dBFS): no aporta evidencia
        queue.async { [self] in analyze(mono) }
    }

    private func analyze(_ mono: [Float]) {
        guard let format, let streamAnalyzer,
              let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(mono.count)) else { return }
        buf.frameLength = AVAudioFrameCount(mono.count)
        let dst = buf.floatChannelData![0]
        var total: Float = 0, low: Float = 0, high: Float = 0
        for (i, v) in mono.enumerated() {
            dst[i] = v
            lpState += lpCoef * (v - lpState)
            lpState2 += lpCoef * (lpState - lpState2)
            tempo.process(v)
            hpState = hpCoef * (hpState + v - hpPrev)
            hpPrev = v
            total += v * v; low += lpState2 * lpState2; high += hpState * hpState
        }
        if total > 0 {
            let k = 0.0005
            lowRatio += (Double(low / total) - lowRatio) * k * Double(mono.count) / 100
            highRatio += (Double(high / total) - highRatio) * k * Double(mono.count) / 100
            lowRatio = min(max(lowRatio, 0), 1); highRatio = min(max(highRatio, 0), 1)
        }
        streamAnalyzer.analyze(buf, atAudioFramePosition: framePos)
        framePos += AVAudioFramePosition(mono.count)
    }

    private func reset() {
        scores.removeAll()
        lowRatio = 0; highRatio = 0
        tempoEstimate = nil
        current = nil; candidate = nil; candidateCount = 0
        lastChange = .distantPast
    }

    // MARK: - SNResultsObserving

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let r = result as? SNClassificationResult, isEnabled else { return }
        let alpha = 0.15  // una ventana cada ~1.5 s → constante de ~10 s
        var seen = Set<String>()
        for c in r.classifications where Self.labels[c.identifier] != nil || c.identifier == "speech" || c.identifier == "music" {
            scores[c.identifier, default: 0] += (c.confidence - scores[c.identifier, default: 0]) * alpha
            seen.insert(c.identifier)
        }
        for k in scores.keys where !seen.contains(k) { scores[k]! *= (1 - alpha) }
        if let t = tempo.estimate() {
            if let old = tempoEstimate, abs(old.bpm - t.bpm) < 4 {
                tempoEstimate = (old.bpm + (t.bpm - old.bpm) * 0.3, old.strength + (t.strength - old.strength) * 0.3)
            } else {
                tempoEstimate = t
            }
        }
        decide()
    }

    func request(_ request: SNRequest, didFailWithError error: Error) {}

    // MARK: - Decisión

    /// Nombres en español de las pistas que usa la decisión.
    private static let labels: [String: String] = [
        "rapping": "rap", "singing": "voz cantada", "accordion": "acordeón", "trumpet": "trompeta",
        "trombone": "trombón", "brass_instrument": "metales", "orchestra": "orquesta", "violin_fiddle": "violín",
        "cello": "violonchelo", "harp": "arpa", "french_horn": "corno", "timpani": "timbales",
        "saxophone": "saxofón", "double_bass": "contrabajo", "vibraphone": "vibráfono", "piano": "piano",
        "electric_guitar": "guitarra eléctrica", "drum_kit": "batería", "bass_guitar": "bajo",
        "synthesizer": "sintetizador", "bass_drum": "bombo", "acoustic_guitar": "guitarra acústica",
        "mandolin": "mandolina", "ukulele": "ukulele", "banjo": "banjo", "steel_guitar_slide_guitar": "guitarra steel",
        "harmonica": "armónica", "cowbell": "cencerro", "marimba_xylophone": "marimba", "steelpan": "steelpan",
        "percussion": "percusión", "drum": "tambores", "snare_drum": "redoblante", "hi_hat": "hi-hat", "screaming": "voces gritadas", "shout": "voces gritadas", "clarinet": "clarinete",
    ]

    private func s(_ k: String) -> Double { scores[k] ?? 0 }

    private func decide() {
        let speech = s("speech"), music = s("music")
        let sub = min(1, max(0, (lowRatio - 0.12) / 0.25))   // energía bajo 80 Hz: 12 % = nada, 37 % = máximo
        let bright = min(1, highRatio * 8)
        let brass = max(s("trumpet"), s("trombone"), s("brass_instrument"))
        let drums = max(s("drum_kit"), s("drum"), s("bass_drum"), s("snare_drum"), s("hi_hat"), s("percussion"))
        let bpm = tempoEstimate?.bpm ?? 0
        let pulse = min(1, max(0, ((tempoEstimate?.strength ?? 0) - 0.1) / 0.3))
        /// 1 dentro del rango de tempo, baja a 0 a 8 BPM de distancia.
        func near(_ lo: Double, _ hi: Double) -> Double {
            guard bpm > 0 else { return 0 }
            let d = bpm < lo ? lo - bpm : (bpm > hi ? bpm - hi : 0)
            return max(0, 1 - d / 8)
        }
        let acousticCues = max(s("electric_guitar"), s("acoustic_guitar"), s("saxophone"), s("accordion"), s("orchestra"), s("violin_fiddle"), s("piano"))

        // Géneros con un instrumento o voz característicos (bono ×1.15) y géneros genéricos,
        // que necesitan varias pistas a la vez (sub-bajo + pulso + tempo).
        var g: [(id: String, name: String, score: Double, cues: [String], tempo: Bool)] = [
            ("g-hiphop", "Hip-hop / Trap", 1.15 * (1.5 * s("rapping") + 0.2 * sub), ["rapping"], false),
            ("g-regional", "Regional mexicano", 1.15 * (1.5 * s("accordion") + 0.6 * brass * s("accordion") + 0.3 * s("clarinet")), ["accordion", "trumpet", "clarinet"], false),
            ("g-classical", "Clásica", 1.15 * (1.2 * s("orchestra") + 0.8 * max(s("violin_fiddle"), s("cello"), s("harp"), s("french_horn"), s("timpani")) - 0.6 * s("drum_kit")),
             ["orchestra", "violin_fiddle", "cello", "harp"], false),
            ("g-jazz", "Jazz", 1.15 * (1.1 * s("saxophone") + 0.7 * s("double_bass") + 0.5 * s("vibraphone") + 0.6 * s("piano") * s("double_bass")),
             ["saxophone", "double_bass", "vibraphone", "piano"], false),
            ("g-metal", "Metal", 1.15 * ((0.9 * s("electric_guitar") + 0.3 * s("drum_kit")) * (0.4 + bright) + 0.8 * max(s("screaming"), s("shout"))),
             ["electric_guitar", "screaming", "drum_kit"], false),
            ("g-rock", "Rock", 1.15 * (1.0 * s("electric_guitar") + 0.4 * s("drum_kit") + 0.3 * s("bass_guitar")), ["electric_guitar", "drum_kit", "bass_guitar"], false),
            ("g-acoustic", "Acústico / Folk", 1.15 * (1.0 * s("acoustic_guitar") + 0.5 * max(s("mandolin"), s("ukulele")) - 0.4 * s("drum_kit")),
             ["acoustic_guitar", "mandolin", "ukulele"], false),
            ("g-country", "Country", 1.15 * (1.1 * s("banjo") + 0.9 * s("steel_guitar_slide_guitar") + 0.6 * s("violin_fiddle") * s("acoustic_guitar")),
             ["banjo", "steel_guitar_slide_guitar", "violin_fiddle"], false),
            ("g-blues", "Blues", 1.15 * (1.2 * s("harmonica") + 0.2 * s("electric_guitar")), ["harmonica", "electric_guitar"], false),
            ("g-salsa", "Salsa / Tropical", 1.15 * (0.9 * s("cowbell") + 0.7 * max(s("marimba_xylophone"), s("steelpan")) + 0.8 * s("percussion") * brass),
             ["cowbell", "marimba_xylophone", "percussion", "trumpet"], false),
            ("g-reggaeton", "Reggaetón / Urbano",
             1.2 * sub * pulse * near(86, 104) * (0.5 + 0.5 * max(s("synthesizer"), drums)) * (1 - 0.8 * acousticCues),
             ["synthesizer", "singing"], true),
            ("g-edm", "Electrónica",
             s("synthesizer") * (0.5 + 0.5 * sub) * (0.4 + 0.6 * near(118, 140) * pulse) * (1 - 0.6 * acousticCues),
             ["synthesizer", "bass_drum"], true),
            ("g-pop", "Pop", 0.7 * s("singing") * (0.5 + 0.5 * max(s("synthesizer"), drums)) * (1 - 0.5 * acousticCues), ["singing", "synthesizer"], false),
        ]
        g.sort { $0.score > $1.score }
        let tempoText = bpm > 0 ? "~\(Int(bpm.rounded())) BPM" : ""
        let ranking = g.prefix(3).map { "\($0.name) \(String(format: "%.2f", $0.score))" }.joined(separator: " · ")
            + (bpm > 0 ? " · \(tempoText), pulso \(Int(pulse * 100)) %, sub-bajo \(Int(sub * 100)) %" : "")

        let next: GenreDetection
        if speech > 0.5 && music < 0.3 {
            next = GenreDetection(presetID: "dialog", label: "Habla / diálogos", reason: "voz hablada", ranking: ranking)
        } else if music < 0.15 && speech < 0.15 {
            return  // todavía sin evidencia suficiente
        } else if let best = g.first, best.score >= 0.35 {
            var cues = best.cues.filter { s($0) > 0.15 }.prefix(2).compactMap { Self.labels[$0] }
            if best.tempo {
                cues.insert("sub-bajo", at: 0)
                if !tempoText.isEmpty { cues.append(tempoText) }
            }
            next = GenreDetection(presetID: best.id, label: best.name,
                                  reason: cues.isEmpty ? "balance del sonido" : cues.joined(separator: ", "), ranking: ranking)
        } else {
            next = GenreDetection(presetID: "warm", label: "Música general", reason: "sin un género claro", ranking: ranking)
        }

        // Histéresis: ~4.5 s de evidencia consistente y al menos 10 s entre cambios.
        if next.presetID == current?.presetID {
            candidate = nil; candidateCount = 0
            if next != current { current = next; onResult(next) }  // actualiza las pistas mostradas
            return
        }
        if candidate == next.presetID { candidateCount += 1 } else { candidate = next.presetID; candidateCount = 1 }
        let first = current == nil
        guard candidateCount >= (first ? 2 : 3), first || Date().timeIntervalSince(lastChange) > 10 else { return }
        current = next
        candidate = nil; candidateCount = 0
        lastChange = Date()
        onResult(next)
    }
}
