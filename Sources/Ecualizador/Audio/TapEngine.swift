import AudioToolbox
import CEQSupport
import CoreAudio
import Foundation

/// Una captura: todo el sistema menos `excluded`, o la mezcla de `processes`.
struct TapSpec: Equatable {
    var global: Bool
    var processes: [AudioObjectID] = []
    var excluded: [AudioObjectID] = []
    /// App con volumen propio (bundle ID); nil = captura compartida, a volumen 100 %.
    var appKey: String?
}

/// Qué capturar y a dónde enviarlo. Las capturas llegan al kernel en este mismo orden.
struct RoutingConfig: Equatable {
    var taps: [TapSpec]
    var outputUID: String
}

/// Captura con Core Audio Process Taps → dispositivo agregado privado → IOProc → kernel DSP → salida.
final class TapEngine {
    private(set) var sampleRate: Double = 48000
    private(set) var bufferFrames: UInt32 = 512
    private(set) var outputName = ""

    private var tapIDs: [AudioObjectID] = []
    private var tapUUIDs: [UUID] = []
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let ioQueue = DispatchQueue(label: "ecualizador.io", qos: .userInteractive)

    func start(_ config: RoutingConfig, kernel: OpaquePointer) throws {
        stop()
        do {
            for t in config.taps { try createTap(t) }
            try createAggregate(outputUID: config.outputUID)
            try startIO(kernel: kernel)
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        if let procID {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        procID = nil
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapIDs.forEach { AudioHardwareDestroyProcessTap($0) }
        tapIDs.removeAll()
        tapUUIDs.removeAll()
    }

    deinit { stop() }

    // MARK: - Pasos

    private func createTap(_ spec: TapSpec) throws {
        let desc: CATapDescription
        if spec.global {
            desc = CATapDescription(stereoGlobalTapButExcludeProcesses: spec.excluded)
        } else {
            desc = CATapDescription(stereoMixdownOfProcesses: spec.processes)
        }
        let uuid = UUID()
        desc.uuid = uuid
        desc.name = "Ecualizador Tap"
        desc.isPrivate = true
        desc.muteBehavior = .mutedWhenTapped   // el audio original se silencia: sólo se oye el ecualizado
        var id = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateProcessTap(desc, &id), "No se pudo crear el tap de audio")
        tapIDs.append(id)
        tapUUIDs.append(uuid)
    }

    private func createAggregate(outputUID: String) throws {
        let uid: String
        if !outputUID.isEmpty, CA.device(forUID: outputUID) != nil {
            uid = outputUID
        } else {
            guard let def = CA.string(CA.defaultOutputDevice, kAudioDevicePropertyDeviceUID) else {
                throw CoreAudioError(what: "No hay dispositivo de salida", status: -1)
            }
            uid = def
        }
        if let dev = CA.device(forUID: uid) { outputName = CA.string(dev, kAudioObjectPropertyName) ?? uid }

        let description: [String: Any] = [
            "name": "Ecualizador (privado)",
            "uid": "ecualizador.aggregate." + UUID().uuidString,
            "master": uid,
            "private": true,
            "stacked": false,
            "tapautostart": true,
            "subdevices": [["uid": uid]],
            "taps": tapUUIDs.map { ["uid": $0.uuidString, "drift": true] },
        ]
        var id = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateAggregateDevice(description as CFDictionary, &id), "No se pudo crear el dispositivo agregado")
        aggregateID = id
        sampleRate = CA.get(id, kAudioDevicePropertyNominalSampleRate, default: Float64(48000))
        bufferFrames = CA.get(id, kAudioDevicePropertyBufferFrameSize, default: UInt32(512))
    }

    private func startIO(kernel: OpaquePointer) throws {
        let k = kernel
        var proc: AudioDeviceIOProcID?
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc, aggregateID, ioQueue) { _, input, _, output, _ in
            eq_kernel_process(k, input, output)
        }, "No se pudo crear el proceso de audio")
        procID = proc
        try check(AudioDeviceStart(aggregateID, proc), "No se pudo iniciar el audio")
    }
}
