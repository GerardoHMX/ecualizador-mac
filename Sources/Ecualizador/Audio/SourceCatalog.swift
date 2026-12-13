import AppKit
import CoreAudio
import Observation

/// App (agrupada) que usa audio en el sistema.
struct AudioApp: Identifiable, Equatable {
    let key: String            // bundle ID de la app principal, o "pid:N"
    var name: String
    var icon: NSImage?
    var processObjects: [AudioObjectID]
    var isPlaying: Bool
    var id: String { key }

    static func == (a: AudioApp, b: AudioApp) -> Bool {
        a.key == b.key && a.name == b.name && a.processObjects == b.processObjects && a.isPlaying == b.isPlaying
    }
}

struct OutputDevice: Identifiable, Equatable {
    let uid: String
    let name: String
    /// macOS puede cambiar su volumen (falso en la mayoría de pantallas HDMI / DisplayPort).
    var hasHardwareVolume = true
    /// «HDMI», «DisplayPort»… para explicar por qué no tiene volumen.
    var connection: String?
    var id: String { uid }
}

/// Catálogo de apps con audio y de dispositivos de salida, siempre al día.
@Observable
@MainActor
final class SourceCatalog {
    private(set) var apps: [AudioApp] = []
    private(set) var outputs: [OutputDevice] = []
    private(set) var defaultOutputUID = ""

    @ObservationIgnored var onProcessesChange: (() -> Void)?
    @ObservationIgnored var onDevicesChange: (() -> Void)?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let ownPID = ProcessInfo.processInfo.processIdentifier

    init() {
        refreshProcesses()
        refreshDevices()
        CA.listen(kAudioHardwarePropertyProcessObjectList) { [weak self] in
            MainActor.assumeIsolated { self?.refreshProcesses() }
        }
        CA.listen(kAudioHardwarePropertyDevices) { [weak self] in
            MainActor.assumeIsolated { self?.refreshDevices() }
        }
        CA.listen(kAudioHardwarePropertyDefaultOutputDevice) { [weak self] in
            MainActor.assumeIsolated { self?.refreshDevices() }
        }
        // El estado "reproduciendo" no siempre notifica: sondeo ligero.
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshProcesses() }
        }
    }

    /// Objetos de proceso de las apps elegidas.
    func processObjects(for keys: Set<String>) -> [AudioObjectID] {
        apps.filter { keys.contains($0.key) }.flatMap(\.processObjects).sorted()
    }

    var ownProcessObject: AudioObjectID { CA.processObject(forPID: ownPID) }

    // MARK: - Procesos

    func refreshProcesses() {
        let objs = CA.array(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList, of: AudioObjectID.self)
        var groups: [String: AudioApp] = [:]
        var order: [String] = []
        for obj in objs {
            let pid: pid_t = CA.get(obj, kAudioProcessPropertyPID, default: pid_t(-1))
            guard pid > 0, pid != ownPID else { continue }
            let bundle = CA.string(obj, kAudioProcessPropertyBundleID) ?? ""
            let running: UInt32 = CA.get(obj, kAudioProcessPropertyIsRunningOutput, default: UInt32(0))
            let (key, name, icon) = Self.identify(pid: pid, bundleID: bundle)
            guard let key else { continue }
            if groups[key] == nil {
                groups[key] = AudioApp(key: key, name: name, icon: icon, processObjects: [], isPlaying: false)
                order.append(key)
            }
            groups[key]!.processObjects.append(obj)
            if running != 0 { groups[key]!.isPlaying = true }
        }
        let list = order.compactMap { groups[$0] }.sorted {
            if $0.isPlaying != $1.isPlaying { return $0.isPlaying }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        let changedObjects = list.map(\.processObjects) != apps.map(\.processObjects) || list.map(\.key) != apps.map(\.key)
        if list != apps { apps = list }
        if changedObjects { onProcessesChange?() }
    }

    /// Agrupa procesos auxiliares (helpers de navegador, WebKit) bajo su app principal.
    private static func identify(pid: pid_t, bundleID: String) -> (String?, String, NSImage?) {
        var key = bundleID
        let hidden: Set<String> = ["com.apple.coreaudiod", "com.apple.audio.AudioComponentRegistrar", "com.apple.controlcenter"]
        if hidden.contains(key) { return (nil, "", nil) }
        if key.hasPrefix("com.apple.WebKit") { key = "com.apple.Safari" }
        if let r = key.range(of: ".helper", options: .caseInsensitive) { key = String(key[..<r.lowerBound]) }
        if key == "org.mozilla.plugincontainer" { key = "org.mozilla.firefox" }

        let ws = NSWorkspace.shared
        if !key.isEmpty, let url = ws.urlForApplication(withBundleIdentifier: key) {
            let name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            return (key, key == "com.apple.Safari" ? "Safari / WebKit" : name, ws.icon(forFile: url.path))
        }
        if let app = NSRunningApplication(processIdentifier: pid) {
            let k = key.isEmpty ? "pid:\(pid)" : key
            return (k, app.localizedName ?? k, app.icon)
        }
        if key.isEmpty { return (nil, "", nil) }
        return (key, key.components(separatedBy: ".").last ?? key, nil)
    }

    // MARK: - Dispositivos

    /// Salida efectiva (la elegida o la predeterminada del sistema).
    func output(for uid: String) -> OutputDevice? {
        let u = uid.isEmpty ? defaultOutputUID : uid
        return outputs.first { $0.uid == u }
    }

    func refreshDevices() {
        let devices = CA.array(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices, of: AudioObjectID.self)
        let list: [OutputDevice] = devices.compactMap { d in
            guard CA.hasStreams(d, scope: kAudioObjectPropertyScopeOutput),
                  let uid = CA.string(d, kAudioDevicePropertyDeviceUID),
                  let name = CA.string(d, kAudioObjectPropertyName),
                  !name.hasPrefix("Ecualizador") else { return nil }
            return OutputDevice(uid: uid, name: name, hasHardwareVolume: CA.hasSettableVolume(d),
                                connection: CA.connectionName(d))
        }
        let def = CA.string(CA.defaultOutputDevice, kAudioDevicePropertyDeviceUID) ?? ""
        let changed = list != outputs || def != defaultOutputUID
        outputs = list
        defaultOutputUID = def
        if changed { onDevicesChange?() }
    }
}
