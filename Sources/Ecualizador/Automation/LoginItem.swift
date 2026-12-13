import Observation
import ServiceManagement

/// «Abrir al iniciar sesión» mediante SMAppService (macOS 13+).
@Observable
@MainActor
final class LoginItem {
    private(set) var status: SMAppService.Status = .notRegistered
    private(set) var error: String?

    init() { refresh() }

    var isEnabled: Bool { status == .enabled }
    var needsApproval: Bool { status == .requiresApproval }

    func refresh() { status = SMAppService.mainApp.status }

    func set(_ on: Bool) {
        error = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            self.error = on ? "No se pudo activar: mueve la app a Aplicaciones e inténtalo de nuevo." : error.localizedDescription
        }
        refresh()
    }

    func openSystemSettings() { SMAppService.openSystemSettingsLoginItems() }
}
