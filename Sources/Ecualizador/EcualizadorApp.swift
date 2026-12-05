import AppKit
import SwiftUI

@MainActor
final class AppState {
    static let shared = AppState()
    let model = EQModel()
    let meters = MeterModel()
    let catalog = SourceCatalog()
    lazy var controller = AudioController(model: model, catalog: catalog, meters: meters)
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { AppState.shared.controller.shutdown() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
struct EcualizadorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private let state = AppState.shared

    var body: some Scene {
        Window("Ecualizador", id: "main") {
            ContentView()
                .environment(state.model)
                .environment(state.meters)
                .environment(state.catalog)
                .environment(state.controller)
        }
        .defaultSize(width: 1440, height: 940)
        .windowStyle(.hiddenTitleBar)

        MenuBarExtra {
            MenuContent()
                .environment(state.model)
                .environment(state.controller)
        } label: {
            Image(systemName: "slider.vertical.3")
        }
    }
}

private struct MenuContent: View {
    @Environment(EQModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        Toggle("Ecualizador encendido", isOn: $model.engineEnabled)
        Toggle("Bypass", isOn: $model.bypass)
        Menu("Preset") {
            ForEach(Presets.all) { p in
                Button((model.settings.presetID == p.id ? "✓ " : "") + p.name) { model.applyPreset(p.id) }
            }
        }
        Divider()
        Button("Abrir ecualizador…") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Salir") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
