import AppKit
import Carbon.HIToolbox

/// Atajos de teclado globales (⌃⌥⌘ + tecla): funcionan aunque la ventana esté cerrada.
/// Usan RegisterEventHotKey, que no requiere permiso de accesibilidad.
@MainActor
final class Hotkeys {
    static let shared = Hotkeys()

    struct Shortcut: Identifiable {
        let id: UInt32
        let keyCode: Int
        let key: String
        let label: String
        let run: @MainActor (EQModel) -> Void
    }

    static let modifiersSymbol = "⌃⌥⌘"
    private static let modifiers = UInt32(controlKey | optionKey | cmdKey)

    static let all: [Shortcut] = [
        Shortcut(id: 1, keyCode: kVK_ANSI_E, key: "E", label: "Encender / apagar") { m in
            m.engineEnabled.toggle()
            HUD.show(m.engineEnabled ? "Ecualizador encendido" : "Ecualizador apagado", icon: "power")
        },
        Shortcut(id: 2, keyCode: kVK_ANSI_B, key: "B", label: "Bypass (comparar)") { m in
            m.bypass.toggle()
            HUD.show(m.bypass ? "Bypass: sonido original" : "Bypass apagado", icon: "arrow.left.arrow.right")
        },
        Shortcut(id: 10, keyCode: kVK_ANSI_C, key: "C", label: "Comparar: alternar ajuste A / B") { m in
            m.toggleAB()
            HUD.show("Ajuste \(m.ab == .a ? "A" : "B") · \(m.presetName)", icon: "rectangle.split.2x1")
        },
        Shortcut(id: 3, keyCode: kVK_RightArrow, key: "→", label: "Siguiente preset") { m in
            m.stepPreset(1)
            HUD.show("Preset: \(m.presetName)", icon: "slider.vertical.3")
        },
        Shortcut(id: 4, keyCode: kVK_LeftArrow, key: "←", label: "Preset anterior") { m in
            m.stepPreset(-1)
            HUD.show("Preset: \(m.presetName)", icon: "slider.vertical.3")
        },
        Shortcut(id: 5, keyCode: kVK_ANSI_A, key: "A", label: "Automático según la música") { m in
            m.autoGenre.toggle()
            HUD.show(m.autoGenre ? "Automático según la música" : "Automático apagado", icon: "waveform.badge.magnifyingglass")
        },
        Shortcut(id: 6, keyCode: kVK_ANSI_M, key: "M", label: "Silenciar") { m in
            m.muted.toggle()
            HUD.show(m.muted ? "Silenciado" : "Con sonido", icon: m.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
        },
        Shortcut(id: 8, keyCode: kVK_UpArrow, key: "↑", label: "Subir volumen (hasta 200 %)") { m in
            m.stepVolume(0.05)
            HUD.show("Volumen \(m.volumeText)" + (m.isBoosted ? " · refuerzo" : ""), icon: "speaker.wave.3.fill")
        },
        Shortcut(id: 9, keyCode: kVK_DownArrow, key: "↓", label: "Bajar volumen") { m in
            m.stepVolume(-0.05)
            HUD.show("Volumen \(m.volumeText)", icon: m.volume < 0.005 ? "speaker.slash.fill" : "speaker.wave.1.fill")
        },
        Shortcut(id: 7, keyCode: kVK_ANSI_O, key: "O", label: "Mostrar la ventana") { _ in
            AppState.shared.showMainWindow()
        },
    ]

    /// Atajos que otra app ya ocupa (no se pudieron registrar).
    private(set) var unavailable: Set<UInt32> = []

    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?

    func setEnabled(_ on: Bool) {
        unregister()
        guard on else { return }
        installHandler()
        for s in Self.all {
            var ref: EventHotKeyRef?
            let hkID = EventHotKeyID(signature: OSType(0x4543_5A52), id: s.id)  // "ECZR"
            let err = RegisterEventHotKey(UInt32(s.keyCode), Self.modifiers, hkID, GetApplicationEventTarget(), 0, &ref)
            if err == noErr, let ref { refs.append(ref) } else { unavailable.insert(s.id) }
        }
    }

    private func unregister() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        unavailable.removeAll()
    }

    private func installHandler() {
        guard handler == nil else { return }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            let err = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard err == noErr else { return err }
            let id = hk.id
            DispatchQueue.main.async { MainActor.assumeIsolated { Hotkeys.shared.fire(id) } }
            return noErr
        }, 1, &type, nil, &handler)
    }

    private func fire(_ id: UInt32) {
        Self.all.first { $0.id == id }?.run(AppState.shared.model)
    }
}
