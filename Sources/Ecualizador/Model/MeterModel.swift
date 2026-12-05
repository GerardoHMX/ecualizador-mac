import Foundation
import Observation

/// Datos en vivo del analizador y los medidores (se actualiza ~30 veces por segundo).
@Observable
@MainActor
final class MeterModel {
    nonisolated static let points = 240

    var pre = [Float](repeating: -120, count: points)
    var post = [Float](repeating: -120, count: points)
    var hold = [Float](repeating: -120, count: points)

    var momentary: Double = -120
    var shortTerm: Double = -120
    var integrated: Double = -120
    var truePeak: Double = -120
    var rms: Double = -120
    var peakL: Double = -120
    var peakR: Double = -120
    var autoGainDB: Double = 0
    var limiterGR: Double = 0
}

struct MeterSnapshot {
    var pre: [Float]
    var post: [Float]
    var hold: [Float]
    var momentary, shortTerm, integrated, truePeak, rms, peakL, peakR, autoGainDB, limiterGR: Double
}

extension MeterModel {
    func apply(_ s: MeterSnapshot) {
        pre = s.pre; post = s.post; hold = s.hold
        momentary = s.momentary; shortTerm = s.shortTerm; integrated = s.integrated
        truePeak = s.truePeak; rms = s.rms; peakL = s.peakL; peakR = s.peakR
        autoGainDB = s.autoGainDB; limiterGR = s.limiterGR
    }
}
