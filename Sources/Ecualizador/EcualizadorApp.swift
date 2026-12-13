import AppKit
import SwiftUI

@MainActor
final class AppState {
    static let shared = AppState()
    let model = EQModel()
    let meters = MeterModel()
    let catalog = SourceCatalog()
    let loginItem = LoginItem()
    let updater = Updater()
    lazy var controller = AudioController(model: model, catalog: catalog, meters: meters)
    /// La pone la interfaz: abre la ventana principal si SwiftUI ya la cerró.
    var openMain: (() -> Void)?

    /// Ventana principal (la de SwiftUI; los avisos flotantes son paneles y no cuentan).
    var mainWindow: NSWindow? { NSApp.windows.first { $0.canBecomeMain && !($0 is NSPanel) } }

    func showMainWindow() {
        // Si estaba sólo en la barra de menús, vuelve al Dock mientras la ventana está abierta.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if let w = mainWindow { w.makeKeyAndOrderFront(nil) } else { openMain?() }
    }

    /// Tema de toda la app (ventana, menús, avisos) y ventana translúcida u opaca.
    func applyAppearance() {
        switch model.theme {
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .system: NSApp.appearance = nil
        }
        if let w = mainWindow {
            w.isOpaque = !model.translucent
            w.backgroundColor = model.translucent ? .clear : .windowBackgroundColor
        }
    }

    /// Sin ventana visible y con la opción activa, la app sale del Dock y queda en la barra de menús.
    func updateDockPolicy() {
        let windowVisible = mainWindow?.isVisible ?? false
        let hide = model.hideDockWhenClosed && !windowVisible
        NSApp.setActivationPolicy(hide ? .accessory : .regular)
    }

    /// Ventana cerrada (botón rojo o ⌘W): pasar a la barra de menús.
    func mainWindowDidClose() {
        guard model.hideDockWhenClosed else { return }
        // Tras cerrarse del todo, para que `isVisible` ya sea falso.
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.updateDockPolicy()
                let key = "aviso.barraDeMenus.mostrado"
                if !UserDefaults.standard.bool(forKey: key) {
                    UserDefaults.standard.set(true, forKey: key)
                    HUD.show("Ecualizador sigue funcionando en la barra de menús", icon: "menubar.arrow.up.rectangle")
                }
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        MainActor.assumeIsolated {
            let state = AppState.shared
            let model = state.model
            Hotkeys.shared.setEnabled(model.hotkeysEnabled)
            model.onHotkeysChange = { Hotkeys.shared.setEnabled(AppState.shared.model.hotkeysEnabled) }
            _ = state.controller
            state.updater.start()
            model.onDockPolicyChange = { AppState.shared.updateDockPolicy() }
            model.onAppearanceChange = { AppState.shared.applyAppearance() }
            state.applyAppearance()
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
                guard let w = note.object as? NSWindow, w.canBecomeMain, !(w is NSPanel) else { return }
                MainActor.assumeIsolated { AppState.shared.mainWindowDidClose() }
            }
            if model.startHidden {
                // Sólo en la barra de menús: la ventana se oculta en cuanto SwiftUI la crea.
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        state.mainWindow?.orderOut(nil)
                        state.updateDockPolicy()
                    }
                }
            } else {
                NSApp.activate(ignoringOtherApps: true)
            }
        }
    }

    /// Clic en el ícono del Dock con la ventana oculta: mostrarla.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag else { return true }
        MainActor.assumeIsolated { AppState.shared.showMainWindow() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppState.shared.controller.shutdown(save: !Uninstaller.inProgress)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct EcualizadorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let state = AppState.shared

    init() {
        // Sin restauración de ventanas: si la app se cerró con la ventana oculta (barra de menús),
        // macOS no la volvía a crear y ni el Dock ni ⌃⌥⌘O podían mostrarla. Así siempre existe
        // y la app decide si mostrarla u ocultarla al abrir.
        UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true])
    }

    var body: some Scene {
        Window("Ecualizador", id: "main") {
            ContentView()
                .environment(state.model)
                .environment(state.meters)
                .environment(state.catalog)
                .environment(state.controller)
                .environment(state.loginItem)
                .environment(state.updater)
        }
        .defaultSize(width: 1440, height: 940)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Buscar actualizaciones…") { AppState.shared.updater.checkFromMenu() }
                Button("Desinstalar Ecualizador…") { Uninstaller.confirmAndUninstall() }
            }
        }

        MenuBarExtra {
            MenuContent()
                .environment(state.model)
                .environment(state.controller)
                .environment(state.loginItem)
                .environment(state.updater)
        } label: {
            Image(systemName: "slider.vertical.3")
        }
    }
}

private struct MenuContent: View {
    @Environment(EQModel.self) private var model
    @Environment(LoginItem.self) private var loginItem
    @Environment(Updater.self) private var updater
    @Environment(AudioController.self) private var controller
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        // Lo primero del menú, con el único ícono y su atajo, para que se encuentre de inmediato.
        Button {
            AppState.shared.openMain = { openWindow(id: "main") }
            AppState.shared.showMainWindow()
        } label: {
            Label("Abrir ecualizador…", systemImage: "macwindow")
        }
        .keyboardShortcut("o")
        Divider()
        Toggle("Ecualizador encendido", isOn: $model.engineEnabled)
        Toggle("Bypass", isOn: $model.bypass)
        Toggle("Silenciar", isOn: $model.muted)
        Button(model.ab == .a ? "Comparar: cambiar al ajuste B" : "Comparar: cambiar al ajuste A") { model.toggleAB() }
        Divider()
        Toggle("Ecualizador", isOn: $model.eqEnabled)
        Toggle("Ecualizador automático", isOn: $model.autoGenre)
        Menu("Preset") {
            ForEach(PresetGroup.allCases, id: \.self) { g in
                Section(g.rawValue) {
                    ForEach(Presets.all.filter { $0.group == g }) { p in
                        Button((model.settings.presetID == p.id ? "✓ " : "") + p.name) { model.applyPreset(p.id) }
                    }
                }
            }
        }
        Toggle("Efectos de sonido", isOn: $model.effects.enabled)
        Menu("Entorno acústico") {
            ForEach(AcousticEnvironment.allCases) { e in
                Button((model.effects.enabled && model.effects.environment == e ? "✓ " : "") + e.label) { model.setEnvironment(e) }
            }
        }
        Toggle("Audio espacial", isOn: $model.spatial.enabled)
        Toggle("Mejoras de audio", isOn: $model.enhance.enabled)
        Divider()
        Menu("Apariencia") {
            Picker("Tema", selection: $model.theme) {
                ForEach(AppTheme.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
            Divider()
            Toggle("Ventana translúcida", isOn: $model.translucent)
        }
        Menu("Automatización") {
            Toggle("Ajustes por salida de audio", isOn: $model.perDeviceProfiles)
            Toggle("Atajos de teclado (\(Hotkeys.modifiersSymbol))", isOn: $model.hotkeysEnabled)
            Toggle("Abrir al iniciar sesión", isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.set($0) }))
            Toggle("Abrir sólo en la barra de menús", isOn: $model.startHidden)
            Toggle("Quitar del Dock al cerrar la ventana", isOn: $model.hideDockWhenClosed)
        }
        Divider()
        if controller.state == .noPermission {
            Button("⚠︎ Falta el permiso de audio: abrir Ajustes…") { NSWorkspace.shared.open(AudioPermission.settingsURL) }
            Divider()
        }
        if let r = updater.available {
            Button("Instalar la versión \(r.version)…") {
                AppState.shared.openMain = { openWindow(id: "main") }
                updater.checkFromMenu()
            }
            Divider()
        }
        Button("Buscar actualizaciones…") {
            AppState.shared.openMain = { openWindow(id: "main") }
            updater.checkFromMenu()
        }
        Button("Desinstalar Ecualizador…") { Uninstaller.confirmAndUninstall() }
        Divider()
        Button("Salir") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
