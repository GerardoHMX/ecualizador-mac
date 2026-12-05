import Foundation
import CEQSupport

/// Diseño de filtros biquad (RBJ Audio EQ Cookbook) y respuesta en magnitud.
enum Biquad {
    static func coefficients(_ spec: FilterSpec, sampleRate fs: Double) -> eq_coef {
        let f0 = min(max(spec.freq, 10), fs * 0.49)
        let q = max(spec.q, 0.05)
        let A = pow(10, spec.gain / 40)
        let w0 = 2 * Double.pi * f0 / fs
        let c = cos(w0), s = sin(w0)
        let alpha = s / (2 * q)
        var b0 = 1.0, b1 = 0.0, b2 = 0.0, a0 = 1.0, a1 = 0.0, a2 = 0.0

        switch spec.type {
        case .peak:
            b0 = 1 + alpha * A; b1 = -2 * c; b2 = 1 - alpha * A
            a0 = 1 + alpha / A; a1 = -2 * c; a2 = 1 - alpha / A
        case .lowShelf:
            let k = 2 * sqrt(A) * alpha
            b0 = A * ((A + 1) - (A - 1) * c + k)
            b1 = 2 * A * ((A - 1) - (A + 1) * c)
            b2 = A * ((A + 1) - (A - 1) * c - k)
            a0 = (A + 1) + (A - 1) * c + k
            a1 = -2 * ((A - 1) + (A + 1) * c)
            a2 = (A + 1) + (A - 1) * c - k
        case .highShelf:
            let k = 2 * sqrt(A) * alpha
            b0 = A * ((A + 1) + (A - 1) * c + k)
            b1 = -2 * A * ((A - 1) + (A + 1) * c)
            b2 = A * ((A + 1) + (A - 1) * c - k)
            a0 = (A + 1) - (A - 1) * c + k
            a1 = 2 * ((A - 1) - (A + 1) * c)
            a2 = (A + 1) - (A - 1) * c - k
        case .highPass:
            b0 = (1 + c) / 2; b1 = -(1 + c); b2 = (1 + c) / 2
            a0 = 1 + alpha; a1 = -2 * c; a2 = 1 - alpha
        case .lowPass:
            b0 = (1 - c) / 2; b1 = 1 - c; b2 = (1 - c) / 2
            a0 = 1 + alpha; a1 = -2 * c; a2 = 1 - alpha
        case .notch:
            b0 = 1; b1 = -2 * c; b2 = 1
            a0 = 1 + alpha; a1 = -2 * c; a2 = 1 - alpha
        }
        return eq_coef(b0: b0 / a0, b1: b1 / a0, b2: b2 / a0, a1: a1 / a0, a2: a2 / a0)
    }

    /// Magnitud en dB de un biquad a la frecuencia `f`.
    static func magnitudeDB(_ k: eq_coef, at f: Double, sampleRate fs: Double) -> Double {
        let w = 2 * Double.pi * f / fs
        let c1 = cos(w), s1 = sin(w), c2 = cos(2 * w), s2 = sin(2 * w)
        let nr = k.b0 + k.b1 * c1 + k.b2 * c2
        let ni = -(k.b1 * s1 + k.b2 * s2)
        let dr = 1 + k.a1 * c1 + k.a2 * c2
        let di = -(k.a1 * s1 + k.a2 * s2)
        let v = 10 * log10((nr * nr + ni * ni) / (dr * dr + di * di))
        return v.isFinite ? max(-60, v) : -60
    }

    /// Ancho de banda en octavas equivalente a un Q.
    static func octaves(forQ q: Double) -> Double {
        2 / log(2) * asinh(1 / (2 * q))
    }
}
