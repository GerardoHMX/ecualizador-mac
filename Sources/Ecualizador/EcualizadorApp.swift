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
        Toggle("Silenciar", isOn: $model.muted)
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
        Button("Abrir ecualizador…") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("Salir") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
