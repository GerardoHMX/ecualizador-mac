import AppKit
import ServiceManagement

/// Desinstalación desde la propia app: manda la app a la Papelera, borra preferencias y cachés
/// y retira el permiso de grabación de audio. La app no instala controladores ni servicios,
/// así que no queda nada más en el sistema.
@MainActor
enum Uninstaller {
    /// Durante la desinstalación no se vuelven a guardar los ajustes al salir.
    private(set) static var inProgress = false

    static func confirmAndUninstall() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "¿Desinstalar Ecualizador?"
        alert.informativeText = """
        Se hará lo siguiente:
        • Se detiene la captura y el audio vuelve a la normalidad.
        • La app se mueve a la Papelera.
        • Se borran tus ajustes y presets guardados.
        • Se retira el permiso de grabación de audio del sistema.
        • Deja de abrirse al iniciar sesión.

        Ecualizador no instala controladores ni servicios, así que no queda nada más en tu Mac.
        """
        alert.addButton(withTitle: "Desinstalar")
        alert.addButton(withTitle: "Cancelar")
        alert.buttons.first?.hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        uninstall()
    }

    private static func uninstall() {
        inProgress = true
        AppState.shared.controller.shutdown(save: false)
        Hotkeys.shared.setEnabled(false)
        AppState.shared.updater.autoCheck = false
        if AppState.shared.loginItem.status != .notRegistered { AppState.shared.loginItem.set(false) }

        let bundleID = Bundle.main.bundleIdentifier ?? "app.ecualizador.mac"
        UserDefaults.standard.removePersistentDomain(forName: bundleID)

        let appURL = Bundle.main.bundleURL
        NSWorkspace.shared.recycle([appURL]) { _, error in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                scheduleCleanup(bundleID: bundleID)
                if error != nil {
                    // Por ejemplo, si se abrió directo desde el .dmg o sin permisos sobre la carpeta.
                    let a = NSAlert()
                    a.messageText = "Falta borrar la app"
                    a.informativeText = "Ya se borraron tus ajustes, pero no se pudo mover la app a la Papelera. Arrastra «Ecualizador» de la carpeta Aplicaciones a la Papelera."
                    a.addButton(withTitle: "Mostrar en Finder")
                    a.runModal()
                    NSWorkspace.shared.activateFileViewerSelecting([appURL])
                }
                NSApp.terminate(nil)
            } }
        }
    }

    /// Termina la limpieza cuando la app ya cerró, para que el sistema no vuelva a escribir las preferencias.
    private static func scheduleCleanup(bundleID: String) {
        let lib = NSHomeDirectory() + "/Library"
        let paths = [
            "\(lib)/Preferences/\(bundleID).plist",
            "\(lib)/Saved Application State/\(bundleID).savedState",
            "\(lib)/Caches/\(bundleID)",
            "\(lib)/HTTPStorages/\(bundleID)",
            "\(lib)/WebKit/\(bundleID)",
        ].map { "'\($0)'" }.joined(separator: " ")
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
        while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
        defaults delete \(bundleID) >/dev/null 2>&1
        rm -rf \(paths)
        tccutil reset AudioCapture \(bundleID) >/dev/null 2>&1
        """
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", script]
        try? p.run()
    }
}
