import SwiftUI

/// Ajustes por salida de audio, atajos de teclado globales y arranque con la sesión.
struct AutomationPanel: View {
    @Environment(EQModel.self) private var model
    @Environment(LoginItem.self) private var loginItem
    @Environment(Updater.self) private var updater
    @AppStorage(SectionKey.automatizacion.storageKey) private var collapsed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CollapsibleHeader(title: "Automatización", collapsed: $collapsed, active: !activeParts.isEmpty,
                              summary: activeParts.isEmpty ? "Nada activo" : "En uso · " + activeParts.joined(separator: ", "),
                              tint: Theme.blue)
            if !collapsed { content }
        }
        .panel(highlight: collapsed && !activeParts.isEmpty ? Theme.blue : nil)
        .onAppear { loginItem.refresh() }
    }

    private var activeParts: [String] {
        var p: [String] = []
        if model.perDeviceProfiles { p.append("por salida") }
        if model.hotkeysEnabled { p.append("atajos") }
        if loginItem.isEnabled { p.append("al iniciar sesión") }
        if let r = updater.available { p.append("versión \(r.version) disponible") }
        return p
    }

    @ViewBuilder
    private var content: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 14) {
            // Ajustes por salida
            OptionRow(icon: "hifispeaker.and.homepod", title: "Ajustes por salida",
                      subtitle: "Cada salida recuerda su sonido: al cambiar de bocinas a audífonos se aplica el suyo",
                      isOn: $model.perDeviceProfiles,
                      help: "Guardar el ecualizador, los efectos, el audio espacial y las mejoras de cada dispositivo de salida")
            if model.perDeviceProfiles {
                DeviceProfilesBox()
            }

            Divider().overlay(Theme.border)

            // Atajos
            OptionRow(icon: "keyboard", title: "Atajos de teclado",
                      subtitle: "Funcionan desde cualquier app, aunque la ventana esté cerrada",
                      isOn: $model.hotkeysEnabled,
                      help: "Atajos globales con \(Hotkeys.modifiersSymbol)")
            if model.hotkeysEnabled {
                ShortcutList()
            }

            Divider().overlay(Theme.border)

            // Inicio de sesión
            OptionRow(icon: "power.circle", title: "Abrir al iniciar sesión",
                      subtitle: "El ecualizador queda listo al prender la Mac",
                      isOn: Binding(get: { loginItem.isEnabled || loginItem.needsApproval }, set: { loginItem.set($0) }),
                      help: "Agregar Ecualizador a los ítems de inicio de sesión")
            if loginItem.needsApproval {
                HStack(spacing: 8) {
                    Text("Falta aprobarlo en Ajustes del Sistema › General › Ítems de inicio.")
                        .font(.system(size: 11)).foregroundStyle(Theme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("Abrir Ajustes") { loginItem.openSystemSettings() }
                        .buttonStyle(ChipStyle(compact: true))
                }
            }
            if let err = loginItem.error {
                Text(err).font(.system(size: 11)).foregroundStyle(Theme.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            OptionRow(icon: "menubar.rectangle", title: "Sólo en la barra de menús",
                      subtitle: "Al abrirse no muestra la ventana; está en el ícono de la barra de menús",
                      isOn: $model.startHidden,
                      help: "Iniciar sin ventana")
            OptionRow(icon: "dock.rectangle", title: "Quitar del Dock al cerrar",
                      subtitle: "Al cerrar la ventana la app sigue funcionando y se abre desde la barra de menús",
                      isOn: $model.hideDockWhenClosed,
                      help: "Ocultar el ícono del Dock mientras la ventana esté cerrada")

            Divider().overlay(Theme.border)

            UpdateRow()
        }
    }
}

private struct OptionRow: View {
    let icon: String
    let title: String
    let subtitle: String
    @Binding var isOn: Bool
    let help: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .frame(width: 28, height: 28)
                .background(isOn ? Theme.blue.opacity(0.18) : Theme.chip, in: RoundedRectangle(cornerRadius: 7))
                .foregroundStyle(isOn ? Theme.blue : Theme.dim)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(subtitle).font(.system(size: 11)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .layoutPriority(-1)
            Spacer(minLength: 4)
            SwitchToggle(isOn: $isOn, tint: Theme.blue).help(help)
        }
    }
}

/// Salida actual y dispositivos que ya tienen su sonido guardado.
private struct DeviceProfilesBox: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        let others = model.deviceProfiles.filter { $0.key != model.activeDeviceUID }.map(\.value.name).sorted()
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green).font(.system(size: 11))
                Text("Ahora: \(model.activeDeviceName.isEmpty ? "salida actual" : model.activeDeviceName)")
                    .font(.system(size: 12, weight: .medium)).lineLimit(1)
            }
            Text(others.isEmpty ? "Cambia de salida y ajusta el sonido: la próxima vez se aplicará solo."
                                : "También guardados: " + others.joined(separator: ", "))
                .font(.system(size: 11)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if !others.isEmpty {
                Button("Olvidar las demás salidas") { model.forgetOtherDevices() }
                    .buttonStyle(ChipStyle(compact: true))
                    .help("Borrar el sonido guardado de las otras salidas")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.border))
    }
}

private struct ShortcutList: View {
    var body: some View {
        let unavailable = Hotkeys.shared.unavailable
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Hotkeys.all) { s in
                HStack(spacing: 8) {
                    Text("\(Hotkeys.modifiersSymbol)\(s.key)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 6).frame(minWidth: 46, minHeight: 20)
                        .background(Theme.chip, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.chipBorder))
                    Text(s.label).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
                    if unavailable.contains(s.id) {
                        Text("ocupado por otra app").font(.system(size: 11)).foregroundStyle(Theme.red)
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.border))
    }
}
