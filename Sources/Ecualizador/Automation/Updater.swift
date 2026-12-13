import AppKit
import Observation

/// Busca versiones nuevas en los releases de GitHub y las instala desde la app:
/// descarga el .dmg, reemplaza la app y la vuelve a abrir.
@Observable
@MainActor
final class Updater {
    struct Release: Equatable {
        let version: String
        let notes: String
        let pageURL: URL
        let dmgURL: URL?
    }

    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(Release)
        case downloading(Release)
        case installing(Release)
        case failed(String)
    }

    private(set) var state: State = .idle
    /// Muestra la hoja de actualización en la ventana principal.
    var showSheet = false
    private(set) var lastCheck: Date? = UserDefaults.standard.object(forKey: Keys.lastCheck) as? Date

    var autoCheck: Bool = UserDefaults.standard.object(forKey: Keys.auto) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(autoCheck, forKey: Keys.auto)
            if autoCheck { checkIfDue() }
        }
    }

    /// Versión que la persona decidió omitir: no se vuelve a anunciar.
    private var skipped: String? {
        get { UserDefaults.standard.string(forKey: Keys.skipped) }
        set { UserDefaults.standard.set(newValue, forKey: Keys.skipped) }
    }

    let currentVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"

    @ObservationIgnored private var timer: Timer?

    private enum Keys {
        static let auto = "actualizaciones.automaticas"
        static let skipped = "actualizaciones.omitida"
        static let lastCheck = "actualizaciones.ultimaRevision"
    }

    private static let api = URL(string: "https://api.github.com/repos/GerardoHMX/ecualizador-mac/releases/latest")!
    static let releasesPage = URL(string: "https://github.com/GerardoHMX/ecualizador-mac/releases/latest")!

    /// Versión nueva que conviene anunciar (en la barra superior y en el menú).
    var available: Release? {
        switch state {
        case .available(let r), .downloading(let r), .installing(let r): r
        default: nil
        }
    }

    var isBusy: Bool {
        switch state {
        case .checking, .downloading, .installing: true
        default: false
        }
    }

    // MARK: - Revisión

    /// Revisión automática: al abrir (con unos segundos de margen) y luego una vez al día.
    func start() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIfDue() }
        }
    }

    private func checkIfDue() {
        guard autoCheck, !isBusy, available == nil else { return }
        if let last = lastCheck, Date().timeIntervalSince(last) < 20 * 3600 { return }
        Task { await check(userInitiated: false) }
    }

    /// `userInitiated`: la pidió la persona; muestra el resultado aunque no haya nada nuevo
    /// y anuncia también una versión omitida.
    func check(userInitiated: Bool) async {
        guard !isBusy else { return }
        state = .checking
        do {
            let r = try await fetchLatest()
            lastCheck = Date()
            UserDefaults.standard.set(lastCheck, forKey: Keys.lastCheck)
            if Self.isNewer(r.version, than: currentVersion), userInitiated || r.version != skipped {
                state = .available(r)
                if !userInitiated { HUD.show("Nueva versión \(r.version) disponible", icon: "arrow.down.circle") }
            } else {
                state = .upToDate
            }
        } catch {
            state = userInitiated ? .failed("No se pudo consultar GitHub. Revisa tu conexión e inténtalo de nuevo.") : .idle
        }
    }

    /// Menú «Buscar actualizaciones…»: abre la hoja y revisa.
    func checkFromMenu() {
        AppState.shared.showMainWindow()
        showSheet = true
        if available == nil { Task { await check(userInitiated: true) } }
    }

    func skip() {
        if let r = available { skipped = r.version }
        state = .upToDate
        showSheet = false
    }

    private func fetchLatest() async throws -> Release {
        var req = URLRequest(url: Self.api, timeoutInterval: 20)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("Ecualizador/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }

        struct Asset: Decodable { let name: String; let browser_download_url: URL }
        struct Payload: Decodable { let tag_name: String; let body: String?; let html_url: URL; let assets: [Asset] }
        let p = try JSONDecoder().decode(Payload.self, from: data)
        let version = p.tag_name.hasPrefix("v") ? String(p.tag_name.dropFirst()) : p.tag_name
        let dmg = p.assets.first { $0.name.lowercased().hasSuffix(".dmg") }?.browser_download_url
        return Release(version: version, notes: p.body ?? "", pageURL: p.html_url, dmgURL: dmg)
    }

    /// Compara versiones numéricas tipo 1.10.0 > 1.9.2.
    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] { s.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 } }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    // MARK: - Instalación

    enum InstallError: LocalizedError {
        case noDMG, badDownload, badPackage, notWritable
        var errorDescription: String? {
            switch self {
            case .noDMG: "Esta versión no trae instalador."
            case .badDownload: "La descarga no se completó."
            case .badPackage: "El instalador descargado no es válido."
            case .notWritable: "No hay permiso para reemplazar la app en su carpeta actual."
            }
        }
    }

    func install() {
        guard let r = available else { return }
        state = .downloading(r)
        Task {
            do {
                let plan = try await prepare(r)
                state = .installing(r)
                try launchReplacer(plan)
                quitForReplacement()
            } catch {
                state = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                // Deja la versión anunciada para poder descargarla desde el navegador.
                lastFailed = r
            }
        }
    }

    /// Cierra la app para que el proceso de reemplazo continúe. Una hoja abierta impide terminar,
    /// así que se cierra primero; si aun así la app sigue viva, se guarda y se sale.
    private func quitForReplacement() {
        showSheet = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NSApp.terminate(nil) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            MainActor.assumeIsolated { AppState.shared.controller.shutdown() }
            exit(0)
        }
    }

    /// Último release cuya instalación falló (para ofrecer la descarga manual).
    private(set) var lastFailed: Release?

    func openDownloadPage() {
        let r = available ?? lastFailed
        NSWorkspace.shared.open(r?.dmgURL ?? r?.pageURL ?? Self.releasesPage)
    }

    private struct Plan { let work: URL; let mount: URL; let newApp: URL; let target: URL }

    /// Descarga y monta el .dmg, y verifica que traiga esta misma app en la versión anunciada.
    private func prepare(_ r: Release) async throws -> Plan {
        guard let dmgURL = r.dmgURL, dmgURL.host == "github.com" else { throw InstallError.noDMG }
        let target = Bundle.main.bundleURL
        let folder = target.deletingLastPathComponent()
        // Una app abierta desde el .dmg o en «translocación» no se puede reemplazar.
        guard FileManager.default.isWritableFile(atPath: folder.path),
              FileManager.default.isWritableFile(atPath: target.path),
              !target.path.contains("/AppTranslocation/") else { throw InstallError.notWritable }

        let work = FileManager.default.temporaryDirectory.appendingPathComponent("ecualizador-actualizacion-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let (tmp, resp) = try await URLSession.shared.download(from: dmgURL)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw InstallError.badDownload }
        let dmg = work.appendingPathComponent("Ecualizador.dmg")
        try FileManager.default.moveItem(at: tmp, to: dmg)

        let mount = work.appendingPathComponent("volumen")
        let attached = await Self.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, dmg.path])
        guard attached else { throw InstallError.badPackage }

        let newApp = mount.appendingPathComponent("Ecualizador.app")
        let info = Bundle(url: newApp)
        let ok = info?.bundleIdentifier == Bundle.main.bundleIdentifier
            && (info?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) == r.version
        let signed = ok ? await Self.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path]) : false
        guard ok, signed else {
            _ = await Self.run("/usr/bin/hdiutil", ["detach", "-force", mount.path])
            throw InstallError.badPackage
        }
        return Plan(work: work, mount: mount, newApp: newApp, target: target)
    }

    /// Cuando la app termina, un proceso aparte reemplaza la app, desmonta el .dmg y abre la versión nueva.
    private func launchReplacer(_ p: Plan) throws {
        func q(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let pid = ProcessInfo.processInfo.processIdentifier
        let staged = p.target.deletingLastPathComponent().appendingPathComponent(".Ecualizador-nueva.app")
        let script = """
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        rm -rf \(q(staged.path))
        if /usr/bin/ditto \(q(p.newApp.path)) \(q(staged.path)); then
          rm -rf \(q(p.target.path)) && mv \(q(staged.path)) \(q(p.target.path))
        fi
        /usr/bin/xattr -dr com.apple.quarantine \(q(p.target.path)) 2>/dev/null
        /usr/bin/hdiutil detach -force \(q(p.mount.path)) >/dev/null 2>&1
        rm -rf \(q(p.work.path))
        /usr/bin/open \(q(p.target.path))
        """
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/sh")
        proc.arguments = ["-c", script]
        try proc.run()
    }

    nonisolated private static func run(_ tool: String, _ args: [String]) async -> Bool {
        await withCheckedContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = args
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            p.terminationHandler = { cont.resume(returning: $0.terminationStatus == 0) }
            do { try p.run() } catch { cont.resume(returning: false) }
        }
    }
}
