import Accelerate
import CEQSupport
import Foundation

/// Analizador de espectro (FFT) + medición BS.1770 + auto-ganancia.
/// Corre en su propia cola, lee los ring buffers del kernel y publica resultados al hilo principal.
final class Analyzer {
    struct Config {
        var targetValue: Double = -14
        var metric: TargetMetric = .lufs
        var autoGain = false
        var running = false
    }

    private let queue = DispatchQueue(label: "ecualizador.analyzer", qos: .userInitiated)
    private var timer: DispatchSourceTimer?
    private let kernel: OpaquePointer
    private let lock = NSLock()
    private var config = Config()
    private var resetFlag = false
    private let publish: (MeterSnapshot) -> Void

    // FFT
    private let log2n: vDSP_Length = 13
    private let n = 8192
    private let fft: FFTSetup
    private var window: [Float]
    private var preHist: [Float]
    private var postHist: [Float]
    private var histPos = 0
    private var real: [Float]
    private var imag: [Float]
    private var mags: [Float]
    private var scratch: [Float]
    private var specPre = [Float](repeating: -120, count: MeterModel.points)
    private var specPost = [Float](repeating: -120, count: MeterModel.points)
    private var specHold = [Float](repeating: -120, count: MeterModel.points)
    private var binRanges: [(Int, Int)] = []
    private var tilt: [Float] = []

    // Medición
    private var sampleRate: Double = 48000
    private var meter: OpaquePointer?
    private var blockSize = 4800
    private var blockFill = 0
    private var blockAcc = eq_meter_result()
    private var blocks: [Double] = []         // energía K por bloque de 100 ms
    private var rmsBlocks: [Double] = []
    private var gated: [Double] = []          // energías de bloques de 400 ms > −70 LUFS
    private var tickPeak = eq_meter_result()
    private var tpHold: Double = -120
    private var pkLHold: Double = -120
    private var pkRHold: Double = -120
    private var autoGain: Double = 0
    private let rawBuf: UnsafeMutablePointer<Float>
    private let rawCap = 65536

    init(kernel: OpaquePointer, publish: @escaping (MeterSnapshot) -> Void) {
        self.kernel = kernel
        self.publish = publish
        fft = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
        window = [Float](repeating: 0, count: n)
        vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_NORM))
        preHist = [Float](repeating: 0, count: n)
        postHist = [Float](repeating: 0, count: n)
        real = [Float](repeating: 0, count: n / 2)
        imag = [Float](repeating: 0, count: n / 2)
        mags = [Float](repeating: 0, count: n / 2)
        scratch = [Float](repeating: 0, count: n)
        rawBuf = .allocate(capacity: 65536 * 2)
        configure(sampleRate: 48000)
    }

    deinit {
        timer?.cancel()
        vDSP_destroy_fftsetup(fft)
        if let meter { eq_meter_destroy(meter) }
        rawBuf.deallocate()
    }

    /// Recibe el audio de entrada (estéreo intercalado) en la cola del analizador; debe copiarlo.
    func setPreSink(_ sink: ((UnsafePointer<Float>, Int) -> Void)?) { queue.async { [self] in preSink = sink } }
    private var preSink: ((UnsafePointer<Float>, Int) -> Void)?

    func setConfig(_ c: Config) { lock.lock(); config = c; lock.unlock() }
    func resetIntegrated() { lock.lock(); resetFlag = true; lock.unlock() }

    func configure(sampleRate sr: Double) {
        queue.async { [self] in
            sampleRate = sr
            if let meter { eq_meter_destroy(meter) }
            meter = eq_meter_create(sr)
            blockSize = max(1, Int(sr / 10))
            blockFill = 0
            blockAcc = eq_meter_result()
            blocks.removeAll(); rmsBlocks.removeAll(); gated.removeAll()
            let hz = sr / Double(n)
            binRanges = MeterModel.points == 0 ? [] : EQModel.curveFrequencies.map { f in
                let lo = max(1, Int(floor(f * 0.971 / hz)))
                let hi = min(n / 2 - 1, max(lo, Int(ceil(f * 1.03 / hz))))
                return (lo, hi)
            }
            tilt = EQModel.curveFrequencies.map { Float(3 * log2($0 / 1000)) }
        }
    }

    func start() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: .milliseconds(33))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    // MARK: - Ciclo

    private func tick() {
        lock.lock()
        let cfg = config
        let reset = resetFlag
        resetFlag = false
        lock.unlock()
        if reset { gated.removeAll() }

        // Pre
        var count = Int(eq_kernel_read_pre(kernel, rawBuf, UInt32(rawCap)))
        pushHistory(&preHist, count: count)
        if count > 0, let preSink { preSink(rawBuf, count) }
        // Post (+ medición)
        count = Int(eq_kernel_read_post(kernel, rawBuf, UInt32(rawCap)))
        let posBefore = histPos
        histPos = posBefore
        pushHistory(&postHist, count: count, advance: true)
        measure(count: count)

        if count == 0 {
            // Sin señal: los medidores caen.
            tickPeak = eq_meter_result()
        }

        computeSpectrum(preHist, into: &specPre)
        computeSpectrum(postHist, into: &specPost)
        for i in 0..<specHold.count { specHold[i] = max(specHold[i] - 0.4, specPost[i]) }

        let mom = loudness(of: blocks.suffix(4))
        let short = loudness(of: blocks.suffix(30))
        let rms = rmsBlocks.isEmpty ? -120 : 10 * log10(max(rmsBlocks.suffix(3).reduce(0, +) / Double(min(3, rmsBlocks.count)), 1e-12))
        let tp = 20 * log10(max(Double(tickPeak.truePeak), 1e-6))
        tpHold = max(tp, tpHold - 0.6)
        pkLHold = max(20 * log10(max(Double(tickPeak.peakL), 1e-6)), pkLHold - 0.8)
        pkRHold = max(20 * log10(max(Double(tickPeak.peakR), 1e-6)), pkRHold - 0.8)
        tickPeak = eq_meter_result()

        // Auto-ganancia: medimos después de aplicarla; "raw" es el nivel sin ella.
        if cfg.autoGain && cfg.running && short > -50 {
            let measured: Double
            switch cfg.metric {
            case .lufs: measured = short
            case .rms: measured = rms
            case .peak: measured = tpHold
            }
            let raw = measured - autoGain
            let want = clamp(cfg.targetValue - raw, -24, 24)
            autoGain += (want - autoGain) * 0.04
        } else if !cfg.autoGain {
            autoGain *= 0.85
            if abs(autoGain) < 0.01 { autoGain = 0 }
        }
        eq_kernel_set_autogain(kernel, Float(pow(10, autoGain / 20)))

        var integrated = -120.0
        if !gated.isEmpty {
            let abs = gated.reduce(0, +) / Double(gated.count)
            let rel = -0.691 + 10 * log10(abs) - 10
            let kept = gated.filter { -0.691 + 10 * log10($0) > rel }
            if !kept.isEmpty { integrated = -0.691 + 10 * log10(kept.reduce(0, +) / Double(kept.count)) }
        }

        let gr = -20 * log10(Double(max(eq_kernel_limiter_gain(kernel), 1e-6)))
        let snap = MeterSnapshot(pre: specPre, post: specPost, hold: specHold,
                                 momentary: mom, shortTerm: short, integrated: integrated, truePeak: tpHold, rms: rms,
                                 peakL: pkLHold, peakR: pkRHold, autoGainDB: autoGain, limiterGR: gr)
        publish(snap)
    }

    private func pushHistory(_ hist: inout [Float], count: Int, advance: Bool = false) {
        var pos = histPos
        let take = min(count, n)
        let start = count - take
        for i in 0..<take {
            let j = (start + i) * 2
            hist[pos] = 0.5 * (rawBuf[j] + rawBuf[j + 1])
            pos = (pos + 1) % n
        }
        if advance { histPos = pos }
    }

    private func measure(count: Int) {
        guard let meter, count > 0 else { return }
        var offset = 0
        while offset < count {
            let chunk = min(count - offset, blockSize - blockFill)
            eq_meter_process(meter, rawBuf + offset * 2, UInt32(chunk), &blockAcc)
            blockFill += chunk
            offset += chunk
            if blockFill >= blockSize {
                blocks.append(blockAcc.kSum / Double(blockSize))
                rmsBlocks.append(blockAcc.sum / Double(2 * blockSize))
                tickPeak.peakL = max(tickPeak.peakL, blockAcc.peakL)
                tickPeak.peakR = max(tickPeak.peakR, blockAcc.peakR)
                tickPeak.truePeak = max(tickPeak.truePeak, blockAcc.truePeak)
                if blocks.count > 40 { blocks.removeFirst(blocks.count - 40) }
                if rmsBlocks.count > 10 { rmsBlocks.removeFirst(rmsBlocks.count - 10) }
                if blocks.count >= 4 {
                    let e = blocks.suffix(4).reduce(0, +) / 4
                    if -0.691 + 10 * log10(max(e, 1e-12)) > -70 { gated.append(e) }
                }
                blockAcc = eq_meter_result()
                blockFill = 0
            }
        }
        // Picos del bloque en curso también cuentan.
        tickPeak.peakL = max(tickPeak.peakL, blockAcc.peakL)
        tickPeak.peakR = max(tickPeak.peakR, blockAcc.peakR)
        tickPeak.truePeak = max(tickPeak.truePeak, blockAcc.truePeak)
    }

    private func loudness(of energies: ArraySlice<Double>) -> Double {
        guard !energies.isEmpty else { return -120 }
        let e = energies.reduce(0, +) / Double(energies.count)
        return max(-120, -0.691 + 10 * log10(max(e, 1e-12)))
    }

    private func computeSpectrum(_ hist: [Float], into out: inout [Float]) {
        // Desenrollar el historial circular (lo más antiguo primero) y aplicar ventana.
        let tail = n - histPos
        scratch.withUnsafeMutableBufferPointer { s in
            hist.withUnsafeBufferPointer { h in
                (s.baseAddress!).update(from: h.baseAddress! + histPos, count: tail)
                (s.baseAddress! + tail).update(from: h.baseAddress!, count: histPos)
            }
        }
        vDSP_vmul(scratch, 1, window, 1, &scratch, 1, vDSP_Length(n))
        real.withUnsafeMutableBufferPointer { rp in
            imag.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                scratch.withUnsafeBufferPointer { sp in
                    sp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) {
                        vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2))
                    }
                }
                vDSP_fft_zrip(fft, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                vDSP_zvmags(&split, 1, &mags, 1, vDSP_Length(n / 2))
            }
        }
        // Escala: seno a 0 dBFS ≈ 0 dB (ventana Hann normalizada, zrip ×2).
        let ref = 20 * log10(Float(n) / 2)
        for i in 0..<binRanges.count {
            let (lo, hi) = binRanges[i]
            var m: Float = 0
            for k in lo...hi where mags[k] > m { m = mags[k] }
            let db = 10 * log10(max(m, 1e-20)) - ref + tilt[i]
            out[i] = out[i] * 0.6 + max(db, -120) * 0.4
        }
    }
}
