import SwiftUI

/// Botón discreto en la barra superior cuando hay una versión nueva.
struct UpdateChip: View {
    @Environment(Updater.self) private var updater

    var body: some View {
        if let r = updater.available {
            Button { updater.showSheet = true } label: {
                Label("Versión \(r.version)", systemImage: "arrow.down.circle.fill")
            }
            .buttonStyle(ChipStyle(selected: true))
            .help("Hay una versión nueva de Ecualizador: ver novedades e instalar")
        }
    }
}

/// Hoja con el estado de la revisión, las novedades y la instalación.
struct UpdateSheet: View {
    @Environment(Updater.self) private var updater

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 26)).foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 17, weight: .bold))
                    Text("Tienes la versión \(updater.currentVersion)").font(.system(size: 12)).foregroundStyle(Theme.muted)
                }
            }

            switch updater.state {
            case .checking, .idle:
                HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Consultando GitHub…").foregroundStyle(Theme.muted) }
            case .upToDate:
                Text("Ya tienes la versión más reciente.").foregroundStyle(Theme.muted)
            case .failed(let msg):
                Text(msg).foregroundStyle(Theme.red).fixedSize(horizontal: false, vertical: true)
            case .available(let r), .downloading(let r), .installing(let r):
                notes(r)
                Text("Se descarga desde GitHub, reemplaza esta app y se vuelve a abrir con tus ajustes. Puede que macOS vuelva a pedir el permiso de audio.")
                    .font(.system(size: 11)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                buttons
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(22)
        .frame(width: 520)
        .background(Theme.panel)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func notes(_ r: Updater.Release) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Novedades")
            ScrollView {
                Text(markdown(r.notes))
                    .font(.system(size: 13))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(maxHeight: 260)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.border))
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch updater.state {
        case .available:
            Button("Omitir esta versión") { updater.skip() }.buttonStyle(ChipStyle())
            Button("Más tarde") { updater.showSheet = false }.buttonStyle(ChipStyle()).keyboardShortcut(.cancelAction)
            Button("Instalar y reiniciar") { updater.install() }.buttonStyle(ChipStyle(selected: true)).keyboardShortcut(.defaultAction)
        case .downloading:
            ProgressView().controlSize(.small)
            Text("Descargando…").font(.system(size: 12)).foregroundStyle(Theme.muted)
        case .installing:
            ProgressView().controlSize(.small)
            Text("Instalando y reiniciando…").font(.system(size: 12)).foregroundStyle(Theme.muted)
        case .failed:
            Button("Cerrar") { updater.showSheet = false }.buttonStyle(ChipStyle()).keyboardShortcut(.cancelAction)
            Button("Descargar desde el navegador") { updater.openDownloadPage(); updater.showSheet = false }
                .buttonStyle(ChipStyle(selected: true))
        case .checking, .idle, .upToDate:
            Button("Cerrar") { updater.showSheet = false }.buttonStyle(ChipStyle()).keyboardShortcut(.defaultAction)
        }
    }

    private var title: String {
        switch updater.state {
        case .available(let r), .downloading(let r), .installing(let r): "Ecualizador \(r.version) está disponible"
        case .upToDate: "Ecualizador está al día"
        case .failed: "No se pudo actualizar"
        case .checking, .idle: "Buscando actualizaciones"
        }
    }

    private var icon: String {
        switch updater.state {
        case .upToDate: "checkmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        default: "arrow.down.circle.fill"
        }
    }

    private var tint: Color {
        switch updater.state {
        case .upToDate: Theme.green
        case .failed: Theme.red
        default: Theme.accent
        }
    }

    private func markdown(_ s: String) -> AttributedString {
        let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        // Encabezados markdown (## …) se muestran como texto simple.
        let cleaned = s.replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                var l = String(line)
                while l.hasPrefix("#") { l.removeFirst() }
                if l.hasPrefix("- ") || l.hasPrefix("* ") { l = "•" + l.dropFirst(1) }
                return l.trimmingCharacters(in: .init(charactersIn: " ")).isEmpty ? "" : l
            }
            .joined(separator: "\n")
        return (try? AttributedString(markdown: cleaned, options: opts)) ?? AttributedString(s)
    }
}

/// Opción y estado de las actualizaciones (panel Automatización).
struct UpdateRow: View {
    @Environment(Updater.self) private var updater

    var body: some View {
        @Bindable var updater = updater
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 13))
                    .frame(width: 28, height: 28)
                    .background(updater.autoCheck ? Theme.blue.opacity(0.18) : Theme.chip, in: RoundedRectangle(cornerRadius: 7))
                    .foregroundStyle(updater.autoCheck ? Theme.blue : Theme.dim)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Avisar de versiones nuevas").font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text("Revisa GitHub una vez al día. Sólo consulta el número de versión.")
                        .font(.system(size: 11)).foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .layoutPriority(-1)
                Spacer(minLength: 4)
                SwitchToggle(isOn: $updater.autoCheck, tint: Theme.blue).help("Buscar actualizaciones automáticamente")
            }
            HStack(spacing: 8) {
                Text(status).font(.system(size: 11)).foregroundStyle(updater.available != nil ? Theme.accent : Theme.muted)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button(updater.available != nil ? "Ver novedades" : "Buscar ahora") { updater.checkFromMenu() }
                    .buttonStyle(ChipStyle(compact: true))
                    .disabled(updater.isBusy)
            }
        }
    }

    private var status: String {
        if let r = updater.available { return "Versión \(r.version) disponible" }
        if updater.state == .checking { return "Buscando…" }
        var s = "Versión \(updater.currentVersion)"
        if let d = updater.lastCheck {
            s += " · revisado " + d.formatted(.relative(presentation: .named))
        }
        return s
    }
}
