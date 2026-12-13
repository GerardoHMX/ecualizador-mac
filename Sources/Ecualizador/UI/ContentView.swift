import AppKit
import SwiftUI

/// Secciones del menú lateral.
enum AppSection: String, CaseIterable, Identifiable {
    case eq, efectos, espacial, mejoras, nivel, fuentes, automatizacion
    var id: String { rawValue }

    var title: String {
        switch self {
        case .eq: "Ecualizador"
        case .efectos: "Efectos"
        case .espacial: "Audio espacial"
        case .mejoras: "Mejoras"
        case .nivel: "Nivel"
        case .fuentes: "Fuentes"
        case .automatizacion: "Automatización"
        }
    }

    var icon: String {
        switch self {
        case .eq: "slider.vertical.3"
        case .efectos: "hifispeaker.2"
        case .espacial: "headphones"
        case .mejoras: "wand.and.stars"
        case .nivel: "speedometer"
        case .fuentes: "square.grid.2x2"
        case .automatizacion: "bolt"
        }
    }

    var tint: Color {
        switch self {
        case .eq: Theme.accent
        case .efectos: Theme.blue
        case .espacial: Theme.green
        case .mejoras: Theme.purple
        default: Theme.textSoft
        }
    }
}

/// Dirección de la guía de uso en el sitio.
let howToUseURL = URL(string: "https://gerardohmx.github.io/ecualizador-mac/#leer-grafica")!

struct ContentView: View {
    @Environment(EQModel.self) private var model
    @Environment(Updater.self) private var updater
    @Environment(\.openWindow) private var openWindow
    @AppStorage("seccion.actual") private var sectionRaw = AppSection.eq.rawValue

    private var section: Binding<AppSection> {
        Binding(get: { AppSection(rawValue: sectionRaw) ?? .eq }, set: { sectionRaw = $0.rawValue })
    }

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(section: section)
            VStack(spacing: 0) {
                TopBar(section: section)
                Divider().overlay(Theme.border)
                PermissionBanner()
                ScrollView {
                    SectionContent(section: section)
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .top)
                }
            }
        }
        .background(background)
        .environment(\.surfaceOpacity, model.surfaceOpacity)
        .foregroundStyle(Theme.text)
        .frame(minWidth: 900, minHeight: 640)
        .onAppear {
            AppState.shared.openMain = { [openWindow] in openWindow(id: "main") }
            NSApp.setActivationPolicy(.regular)
            AppState.shared.applyAppearance()
        }
        .sheet(isPresented: Binding(get: { updater.showSheet }, set: { updater.showSheet = $0 })) { UpdateSheet() }
    }

    /// Fondo sólido, o con la opacidad elegida para dejar ver lo que hay detrás.
    private var background: some View {
        Theme.window.opacity(model.translucent ? model.windowOpacity : 1).ignoresSafeArea()
    }
}

// MARK: - Menú lateral

/// Menú de secciones: expandido (ícono + nombre) o sólo íconos. Se recuerda cómo se dejó.
private struct Sidebar: View {
    @Binding var section: AppSection
    @Environment(EQModel.self) private var model
    @Environment(AudioController.self) private var controller
    @Environment(LoginItem.self) private var loginItem
    @Environment(\.surfaceOpacity) private var surfaceOpacity
    @AppStorage("barraLateral.expandida") private var expanded = true
    @State private var confirmReset = false
    @State private var showAppearance = false

    var body: some View {
        VStack(alignment: expanded ? .leading : .center, spacing: 4) {
            // Los semáforos de la ventana quedan arriba a la izquierda
            Group {
                if expanded {
                    HStack { Spacer(); toggleButton }.frame(height: 28)
                } else {
                    Color.clear.frame(height: 22)
                    toggleButton
                }
            }
            .padding(.bottom, 10)

            ForEach(AppSection.allCases) { s in item(s) }

            Spacer(minLength: 12)

            Link(destination: howToUseURL) {
                row(icon: "questionmark.circle", title: "Cómo usar", trailing: Image(systemName: "arrow.up.right.square").font(.system(size: 11)).foregroundStyle(Theme.dim))
            }
            .buttonStyle(.plain)
            .help("Cómo usar Ecualizador (abre la guía en el sitio)")

            if expanded { themeBox } else { themeCycleButton }

            settingsMenu
        }
        .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 12)
        .frame(width: expanded ? 220 : 76)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.header.opacity(surfaceOpacity))
        .overlay(alignment: .trailing) { Rectangle().fill(Theme.border).frame(width: 1) }
        .animation(.easeInOut(duration: 0.2), value: expanded)
    }

    private var toggleButton: some View {
        Button { expanded.toggle() } label: {
            Image(systemName: "sidebar.left")
                .font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 28)
                .foregroundStyle(Theme.textSoft)
                .background(Theme.chip, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.chipBorder))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(expanded ? "Contraer menú (sólo íconos)" : "Expandir menú (íconos y nombres)")
    }

    private func item(_ s: AppSection) -> some View {
        let on = inUse(s)
        let selected = section == s
        return Button { section = s } label: {
            HStack(spacing: 12) {
                Image(systemName: s.icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(s.tint)
                    .frame(width: 22)
                    .overlay(alignment: .topTrailing) {
                        if !expanded { dot(s, on).offset(x: 8, y: -6) }
                    }
                if expanded {
                    Text(s.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    dot(s, on)
                }
            }
            .foregroundStyle(selected ? Theme.text : Theme.textSoft)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: expanded ? .leading : .center)
            .background(selected ? Theme.chip : Color.clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(s.title + (on ? " · en uso" : ""))
        .accessibilityLabel(s.title + (on ? ", en uso" : ""))
    }

    private func dot(_ s: AppSection, _ on: Bool) -> some View {
        Circle().fill(on ? s.tint : Theme.dim.opacity(0.35)).frame(width: 7, height: 7)
    }

    /// Fila genérica (ícono + texto) que respeta el modo expandido o sólo íconos.
    private func row<T: View>(icon: String, title: String, trailing: T) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium)).frame(width: 22)
            if expanded {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 4)
                trailing
            }
        }
        .foregroundStyle(Theme.textSoft)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 40, alignment: expanded ? .leading : .center)
        .contentShape(Rectangle())
    }

    // MARK: Tema

    private var themeBox: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel("Tema")
                Spacer()
                Text(themeName).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.textSoft)
            }
            HStack(spacing: 2) {
                themeButton(.dark, "moon.fill", "Oscuro")
                themeButton(.light, "sun.max.fill", "Claro")
                themeButton(.system, "circle.lefthalf.filled", "Automático (como macOS)")
            }
            .padding(3)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Theme.border))
            HStack {
                Text("Translúcida").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.textSoft)
                Spacer()
                SwitchToggle(isOn: $model.translucent).help("Ventana translúcida: deja ver lo que hay detrás")
            }
        }
        .padding(10)
        .background(Theme.chip.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
        .padding(.vertical, 4)
    }

    private func themeButton(_ t: AppTheme, _ icon: String, _ label: String) -> some View {
        let on = model.theme == t
        return Button { model.theme = t } label: {
            Image(systemName: icon)
                .font(.system(size: 12))
                .frame(maxWidth: .infinity, minHeight: 26)
                .foregroundStyle(on ? Theme.text : Theme.dim)
                .background(on ? Theme.chip : Color.clear, in: RoundedRectangle(cornerRadius: 7))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Tema " + label.lowercased())
        .accessibilityLabel("Tema " + label.lowercased())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var themeCycleButton: some View {
        Button {
            model.theme = model.theme == .dark ? .light : (model.theme == .light ? .system : .dark)
        } label: {
            row(icon: model.theme == .dark ? "moon.fill" : (model.theme == .light ? "sun.max.fill" : "circle.lefthalf.filled"),
                title: "Tema", trailing: EmptyView())
        }
        .buttonStyle(.plain)
        .help("Tema: \(themeName) (clic para cambiar)")
    }

    private var themeName: String {
        switch model.theme {
        case .dark: "Oscuro"
        case .light: "Claro"
        case .system: "Automático"
        }
    }

    // MARK: Ajustes

    private var settingsMenu: some View {
        Menu {
            Button("Apariencia…", systemImage: "paintpalette") { showAppearance = true }
            Button("Restablecer todo…", systemImage: "arrow.counterclockwise") { confirmReset = true }
            Divider()
            Button("Buscar actualizaciones…", systemImage: "arrow.down.circle") { AppState.shared.updater.checkFromMenu() }
            Button("Desinstalar Ecualizador…", systemImage: "trash") { Uninstaller.confirmAndUninstall() }
        } label: {
            row(icon: "gearshape", title: "Ajustes", trailing: Image(systemName: "chevron.up.chevron.down").font(.system(size: 10)).foregroundStyle(Theme.dim))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .help("Ajustes: apariencia, restablecer, actualizaciones y desinstalar")
        .popover(isPresented: $showAppearance, arrowEdge: .trailing) { AppearancePopover() }
        .confirmationDialog("¿Restablecer todo?", isPresented: $confirmReset) {
            Button("Restablecer todo", role: .destructive) { model.resetAll() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("El ecualizador, los efectos de sonido, el audio espacial, las mejoras, el volumen (general y de cada app), el balance y el objetivo de nivel vuelven a sus valores de fábrica. Se conservan «Igualar sonoridad», el limitador, las apps interceptadas y la salida de audio.")
        }
    }

    private func inUse(_ s: AppSection) -> Bool {
        switch s {
        case .eq: model.eqEnabled
        case .efectos: model.effects.enabled
        case .espacial: model.spatial.enabled
        case .mejoras: model.enhance.enabled
        case .nivel: model.autoGain || model.limiter
        case .fuentes: controller.isRunning
        case .automatizacion: model.perDeviceProfiles || model.hotkeysEnabled || loginItem.isEnabled
        }
    }
}

// MARK: - Barra superior

private struct TopBar: View {
    @Binding var section: AppSection
    @Environment(EQModel.self) private var model
    @Environment(AudioController.self) private var controller
    @Environment(\.surfaceOpacity) private var surfaceOpacity

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { title; Spacer(minLength: 8); UpdateChip(); LoudnessBadge(section: $section); VolumeControl(); ab; bypass; power }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 14) { title; Spacer(minLength: 8); UpdateChip(); bypass; power }
                HStack(spacing: 14) { LoudnessBadge(section: $section); VolumeControl(); Spacer(minLength: 8); ab }
            }
        }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 12)
        .background(Theme.header.opacity(surfaceOpacity))
    }

    /// El preset como título grande, con su menú; arriba, de dónde viene y a dónde va el audio.
    private var title: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.muted)
                .lineLimit(1).truncationMode(.middle).help(subtitle)
            PresetTitleMenu()
        }
        .layoutPriority(-1)
    }

    private var subtitle: String {
        let what = model.systemWide ? "todo el sistema" : "\(model.selectedApps.count) apps"
        let route = controller.isRunning ? "\(what) → \(controller.outputName)" : "sin interceptar"
        let kind = model.isAdvanced ? "Modo avanzado" : (model.autoGenre ? "Preset · automático según la música" : "Preset")
        return "\(kind) · \(route)"
    }

    private var ab: some View {
        HStack(spacing: 2) {
            Button("A") { model.switchAB(to: .a) }.buttonStyle(ChipStyle(selected: model.ab == .a, compact: true))
                .help("Ajuste A. A y B guardan dos versiones del ecualizador para compararlas mientras suena la música. Alterna con \(Hotkeys.modifiersSymbol)C.")
            Button("B") { model.switchAB(to: .b) }.buttonStyle(ChipStyle(selected: model.ab == .b, compact: true))
                .help("Ajuste B. La primera vez empieza como copia de A: cámbialo y compara. Alterna con \(Hotkeys.modifiersSymbol)C.")
        }
    }

    private var bypass: some View {
        Button("Bypass") { model.bypass.toggle() }
            .buttonStyle(ChipStyle(selected: model.bypass))
            .help("Escuchar sin ningún procesamiento")
    }

    private var power: some View {
        Button {
            model.engineEnabled.toggle()
        } label: {
            Label(model.engineEnabled ? "Encendido" : "Apagado", systemImage: "power")
        }
        .buttonStyle(ChipStyle(selected: model.engineEnabled))
        .help("Encender/apagar la captura de audio")
    }
}

/// Título grande con el preset actual; al pulsarlo, la lista de presets.
private struct PresetTitleMenu: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        Menu {
            Toggle("Automático según la música", isOn: Binding(get: { model.autoGenre }, set: { model.autoGenre = $0 }))
            Divider()
            ForEach(PresetGroup.allCases, id: \.self) { g in
                Section(g.rawValue) {
                    ForEach(Presets.all.filter { $0.group == g }) { p in
                        Button((currentPreset == p.id ? "✓ " : "") + p.name) { model.applyPreset(p.id) }
                    }
                }
            }
            Divider()
            Button(model.isAdvanced ? "Volver a 10 bandas" : "Modo avanzado (bandas libres)") {
                model.setMode(model.isAdvanced ? .graphic : .advanced)
            }
        } label: {
            HStack(spacing: 8) {
                Text(model.presetName).font(.system(size: 24, weight: .bold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Elegir preset o modo")
    }

    private var currentPreset: String? { model.isAdvanced ? model.settings.advancedPresetID : model.settings.presetID }
}

/// Sonoridad a corto plazo y un mini medidor; al pulsarlo lleva a la sección Nivel.
private struct LoudnessBadge: View {
    @Binding var section: AppSection
    @Environment(EQModel.self) private var model
    @Environment(MeterModel.self) private var m

    var body: some View {
        let t = model.target
        let v = m.shortTerm
        let has = v > -99
        let onTarget = has && abs(v - t.value) < 1
        Button { section = .nivel } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(formatLevel(v)).font(.system(size: 17, weight: .semibold, design: .monospaced))
                    Text(has ? (onTarget ? "LUFS · en objetivo" : "LUFS · objetivo \(t.label)") : "LUFS · sin señal")
                        .font(.system(size: 10)).foregroundStyle(onTarget ? Theme.green : Theme.muted)
                }
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { i, h in
                        RoundedRectangle(cornerRadius: 1.5).fill(i >= bars.count - 2 ? Theme.accent : Theme.blue)
                            .frame(width: 3, height: max(3, 26 * h))
                    }
                }
                .frame(height: 26, alignment: .bottom)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Sonoridad · ver medidores y objetivo de nivel")
    }

    /// Doce barras del espectro de salida (de graves a agudos), 0–1.
    private var bars: [Double] {
        let post = m.post
        guard post.count >= 12 else { return Array(repeating: 0.1, count: 12) }
        let step = post.count / 12
        return (0..<12).map { i in
            let slice = post[(i * step)..<min(post.count, (i + 1) * step)]
            let db = Double(slice.max() ?? -90)
            return clamp((db + 80) / 70, 0, 1)
        }
    }
}

// MARK: - Aviso de permiso de audio

/// Visible en todas las pestañas cuando macOS no deja grabar el audio del sistema.
private struct PermissionBanner: View {
    @Environment(AudioController.self) private var controller

    var body: some View {
        if controller.state == .noPermission {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 18)).foregroundStyle(Theme.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ecualizador no tiene permiso para grabar el audio del sistema").font(.system(size: 13, weight: .semibold))
                    Text("Tu sonido sigue normal, pero sin ecualizar. Actívalo en Ajustes del Sistema › Privacidad y seguridad › Grabación de pantalla y audio del sistema › Ecualizador. Al volver, la app lo detecta sola.")
                        .font(.system(size: 12)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button("Abrir Ajustes") { NSWorkspace.shared.open(AudioPermission.settingsURL) }
                    .buttonStyle(ChipStyle(selected: true))
                Button("Reintentar") { controller.retry() }
                    .buttonStyle(ChipStyle())
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(Theme.red.opacity(0.12))
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.red.opacity(0.35)).frame(height: 1) }
        }
    }
}

// MARK: - Contenido de cada sección

private struct SectionContent: View {
    @Binding var section: AppSection

    var body: some View {
        switch section {
        case .eq: EqualizerSection(section: $section)
        case .efectos: SingleSection { SoundEffectsCard() }
        case .espacial: SingleSection { SpatialCard() }
        case .mejoras: SingleSection { EnhancementsCard() }
        case .nivel: SingleSection { LevelPanel() }
        case .fuentes: SingleSection { SourcesPanel() }
        case .automatizacion: SingleSection { AutomationPanel() }
        }
    }
}

/// Una sección con un solo panel, a un ancho cómodo de leer.
private struct SingleSection<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content.frame(maxWidth: 760).frame(maxWidth: .infinity)
    }
}

/// Ecualizador: gráfica protagonista, géneros, encendido y preamp, y las bandas.
private struct EqualizerSection: View {
    @Binding var section: AppSection

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 10) {
                Toolbar()
                GraphView().frame(minHeight: 320, idealHeight: 380)
                Legend()
            }
            .panel(padding: 14)
            PresetChips()
            EqualizerStrip()
            BandStrip()
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    BandDetail()
                    ToneView().frame(width: 300)
                }
                VStack(spacing: 12) {
                    BandDetail()
                    ToneView()
                }
            }
        }
    }
}

/// Géneros (y el modo automático) bajo la gráfica, en varios renglones si no caben en uno.
private struct PresetChips: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        let current = model.isAdvanced ? model.settings.advancedPresetID : model.settings.presetID
        // Salta de renglón cuando no caben: todos los presets a la vista, sin desplazamiento lateral.
        FlowLayout(spacing: 6, lineSpacing: 6) {
                Button { model.autoGenre.toggle() } label: {
                    Label(model.autoGenre ? (model.detected.map { "Automático · \($0.label)" } ?? "Automático · escuchando…") : "Automático",
                          systemImage: "waveform.badge.magnifyingglass")
                }
                .buttonStyle(ChipStyle(selected: model.autoGenre))
                .help(model.isAdvanced ? "Elegir el preset según la música: ajusta las 10 bandas base y respeta las que agregaste"
                                       : "Elegir el preset según la música que suena")
                ForEach(Presets.all) { p in
                    Button(p.name) { model.applyPreset(p.id) }
                        .buttonStyle(ChipStyle(selected: !model.autoGenre && current == p.id))
                        .help(p.desc.isEmpty ? p.name : p.desc)
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Franja del ecualizador: encender/apagar, preset actual y preamp. Los demás controles de sonido
/// (efectos, audio espacial, mejoras) tienen su propia pestaña.
private struct EqualizerStrip: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { status; Spacer(minLength: 12); preamp.frame(width: 300); compensate; SwitchToggle(isOn: $model.eqEnabled).help(toggleHelp) }
            VStack(alignment: .leading, spacing: 12) {
                HStack { status; Spacer(minLength: 12); SwitchToggle(isOn: $model.eqEnabled).help(toggleHelp) }
                HStack(spacing: 12) { preamp; compensate }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .panel(padding: 0)
    }

    private var toggleHelp: String { "Encender/apagar el ecualizador (bandas y tono)" }

    private var status: some View {
        HStack(spacing: 10) {
            Image(systemName: "slider.vertical.3")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(model.eqEnabled ? Theme.accent.opacity(0.18) : Theme.chip, in: RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(model.eqEnabled ? Theme.accent : Theme.dim)
            VStack(alignment: .leading, spacing: 2) {
                Text("Ecualizador").font(.system(size: 14, weight: .semibold))
                Text(model.eqEnabled ? "En uso · \(model.presetName)" : "Apagado: la curva no se aplica")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(model.eqEnabled ? Theme.accent : Theme.dim)
                    .lineLimit(1)
            }
        }
    }

    private var preamp: some View {
        HStack(spacing: 10) {
            Text("Preamp").font(.system(size: 12)).foregroundStyle(Theme.muted)
            Slider(value: Binding(get: { model.settings.preamp },
                                  set: { model.settings.preamp = ($0 * 10).rounded() / 10 }), in: -15...15)
                .controlSize(.small)
                .tint(Theme.accent)
                .help("Ganancia antes del EQ: deja margen a los realces")
            Text(formatDB(model.settings.preamp) + " dB").font(Theme.mono).foregroundStyle(Theme.textSoft)
                .frame(width: 62, alignment: .trailing)
        }
    }

    private var compensate: some View {
        let mb = model.maxBoost
        return Button("Compensar picos") { model.compensatePreamp() }
            .buttonStyle(ChipStyle(compact: true))
            .disabled(mb <= 0.05)
            .help(mb > 0.05 ? "Bajar el preamp \(String(format: "%.1f", mb)) dB para evitar saturación" : "La curva no tiene realces que compensar")
    }
}

/// Volumen general de la fuente interceptada (hasta 200 %), con silencio y acceso al balance.
private struct VolumeControl: View {
    @Environment(EQModel.self) private var model
    @State private var showDetails = false

    var body: some View {
        let v = model.volume
        let silent = model.muted || v < 0.005
        HStack(spacing: 8) {
            Button { model.muted.toggle() } label: {
                Image(systemName: silent ? "speaker.slash.fill" : (v < 0.34 ? "speaker.wave.1.fill" : (v < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")))
                    .font(.system(size: 13))
                    .frame(width: 22, height: 22)
                    .foregroundStyle(silent ? Theme.red : Theme.muted)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(model.muted ? "Quitar silencio" : "Silenciar")
            VolumeSlider()
                .frame(width: 140)
            Button { showDetails.toggle() } label: {
                HStack(spacing: 4) {
                    Text(model.volumeText)
                        .font(Theme.mono)
                        .foregroundStyle(model.isBoosted ? Theme.accent : Theme.textSoft)
                    if model.balance != 0 {
                        Image(systemName: model.balance < 0 ? "l.circle.fill" : "r.circle.fill")
                            .font(.system(size: 10)).foregroundStyle(Theme.blue)
                    }
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.dim)
                }
                .frame(minWidth: 58, alignment: .trailing)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Volumen, refuerzo y balance izquierda/derecha")
            .popover(isPresented: $showDetails, arrowEdge: .bottom) { VolumePopover() }
        }
    }
}

/// Deslizador 0–200 % con marca en 100 % y un pequeño imán ahí, para no entrar al refuerzo sin querer.
private struct VolumeSlider: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        Slider(value: Binding(get: { model.volume }, set: { new in
            model.volume = abs(new - 1) < 0.03 ? 1 : new
            if model.muted { model.muted = false }
        }), in: 0...EQModel.maxVolume)
            .controlSize(.small)
            .tint(model.isBoosted ? Theme.red : Theme.accent)
            .overlay(alignment: .center) {
                Rectangle().fill(Theme.dim).frame(width: 1, height: 12).allowsHitTesting(false)
            }
            .help("Volumen general: a partir de 100 % es refuerzo (hasta +12 dB)")
            .accessibilityValue(model.volumeText)
    }
}

/// Detalle de volumen: refuerzo, balance y aviso para salidas sin control de volumen (HDMI, DisplayPort).
private struct VolumePopover: View {
    @Environment(EQModel.self) private var model
    @Environment(SourceCatalog.self) private var catalog
    @Environment(AudioController.self) private var controller

    var body: some View {
        @Bindable var model = model
        let out = catalog.output(for: model.outputUID)
        VStack(alignment: .leading, spacing: 16) {
            Text("Volumen y balance").font(.system(size: 15, weight: .semibold))

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionLabel("Volumen")
                    Spacer()
                    Text(model.volumeText).font(Theme.mono).foregroundStyle(model.isBoosted ? Theme.accent : Theme.text)
                }
                VolumeSlider()
                HStack {
                    Text("0 %"); Spacer(); Text("100 %"); Spacer(); Text("200 %")
                }
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.dim)
                if model.isBoosted {
                    Label("Refuerzo de +\(String(format: "%.1f", (model.volume - 1) * EQModel.boostDB)) dB. Un limitador evita que sature; con audífonos, súbelo con cuidado.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11)).foregroundStyle(Theme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionLabel("Balance")
                    Spacer()
                    Text(model.balanceText).font(Theme.mono)
                    Button("Centrar") { model.balance = 0 }
                        .buttonStyle(ChipStyle(compact: true))
                        .disabled(model.balance == 0)
                }
                HStack(spacing: 8) {
                    Text("I").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.dim)
                    Slider(value: Binding(get: { model.balance }, set: { model.balance = abs($0) < 0.04 ? 0 : ($0 * 100).rounded() / 100 }),
                           in: -1...1)
                        .controlSize(.small)
                        .tint(Theme.blue)
                        .help("Más sonido a la izquierda o a la derecha")
                    Text("D").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.dim)
                }
            }

            if let out, !out.hasHardwareVolume {
                note("tv", Theme.blue,
                     "\(out.name)\(out.connection.map { " (\($0))" } ?? "") no deja cambiar el volumen desde macOS, así que las teclas de volumen no hacen nada con esta salida. Contrólalo aquí o con \(Hotkeys.modifiersSymbol)↑ / \(Hotkeys.modifiersSymbol)↓.")
            }
            if !controller.isRunning {
                note("pause.circle", Theme.accent, "El volumen y el balance sólo actúan mientras el ecualizador está encendido y procesando.")
            } else if !model.systemWide {
                note("app.badge", Theme.dim, "Sólo afecta a las apps interceptadas. Activa «Todo el sistema» para controlar todo el sonido.")
            }
        }
        .padding(18)
        .frame(width: 340)
        .background(Theme.panel)
        .foregroundStyle(Theme.text)
    }

    private func note(_ icon: String, _ tint: Color, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundStyle(tint).font(.system(size: 12))
            Text(text).font(.system(size: 11)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.border))
    }
}

private struct Toolbar: View {
    @Environment(EQModel.self) private var model
    @AppStorage(GraphStyle.storageKey) private var styleRaw = GraphStyle.clasica.rawValue

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { mode; range; Spacer(minLength: 16); view; analyzer }
            VStack(alignment: .leading, spacing: 8) { HStack(spacing: 16) { mode; range }; HStack(spacing: 16) { view; analyzer } }
            VStack(alignment: .leading, spacing: 8) { HStack(spacing: 16) { mode; range }; view; analyzer }
            VStack(alignment: .leading, spacing: 8) { mode; range; view; analyzer }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Estilo de la gráfica: clásica, barras RGB o neón.
    private var view: some View {
        HStack(spacing: 4) {
            SectionLabel("Vista").padding(.trailing, 4)
            ForEach(GraphStyle.allCases) { st in
                Button { styleRaw = st.rawValue } label: { Label(st.label, systemImage: st.icon) }
                    .buttonStyle(ChipStyle(selected: styleRaw == st.rawValue))
                    .help("Ver la gráfica en estilo \(st.label.lowercased())")
            }
        }
    }

    private var mode: some View {
        HStack(spacing: 4) {
            SectionLabel("Modo").padding(.trailing, 4)
            ForEach(EQMode.allCases) { m in
                Button(m.label) { model.setMode(m) }
                    .buttonStyle(ChipStyle(selected: model.settings.mode == m))
                    .help(m == .graphic
                          ? "10 bandas fijas con presets por género"
                          : "Bandas libres (hasta \(advancedMaxBands)): elige tipo de filtro, frecuencia, ganancia y Q de cada una")
            }
        }
    }

    private var range: some View {
        HStack(spacing: 4) {
            SectionLabel("Rango").padding(.trailing, 4)
            ForEach([6.0, 12, 15, 18], id: \.self) { r in
                Button("±\(Int(r)) dB") { model.setRange(r) }
                    .buttonStyle(ChipStyle(selected: model.range == r))
                    .help("Escala máxima de ganancia")
            }
        }
    }

    private var analyzer: some View {
        HStack(spacing: 4) {
            SectionLabel("Analizador").padding(.trailing, 4)
            Button("Pre") { model.showPre.toggle() }.buttonStyle(ChipStyle(selected: model.showPre)).help("Espectro antes del EQ")
            Button("Post") { model.showPost.toggle() }.buttonStyle(ChipStyle(selected: model.showPost)).help("Espectro después del EQ")
            Button("Retener picos") { model.holdPeaks.toggle() }.buttonStyle(ChipStyle(selected: model.holdPeaks)).help("Marcar picos recientes")
        }
    }
}

private struct Legend: View {
    @Environment(EQModel.self) private var model
    @AppStorage(GraphStyle.storageKey) private var styleRaw = GraphStyle.clasica.rawValue

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) { keys; Spacer(minLength: 18); hint }
            VStack(alignment: .leading, spacing: 6) { keys; hint }
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.muted)
    }

    private var hint: some View {
        Text(model.isAdvanced
             ? "Avanzado · \(model.settings.advancedBands.count)/\(advancedMaxBands) bandas · Arrastra un punto en cualquier dirección · Doble clic en un espacio vacío: nueva banda"
             : "10 bandas ISO · Arrastra un punto hacia arriba o abajo · Doble clic en un punto: 0 dB")
            .fixedSize(horizontal: false, vertical: true)
    }

    private var keys: some View {
        FlowLayout(spacing: 18, lineSpacing: 6) {
            switch GraphStyle(rawValue: styleRaw) ?? .clasica {
            case .clasica:
                HStack(spacing: 6) { RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 16, height: 3); Text("Curva de EQ") }
                HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(Theme.blue).frame(width: 12, height: 12); Text("Espectro post-EQ") }
                HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x5B6472)).frame(width: 12, height: 12); Text("Espectro pre-EQ") }
            case .barras:
                HStack(spacing: 6) { RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 16, height: 3); Text("Curva de EQ") }
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(LinearGradient(colors: (0..<6).map { Color(hue: Double($0) / 5 * 0.83, saturation: 0.88, brightness: 1) },
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: 28, height: 12)
                    Text(model.showPost ? "Espectro post-EQ en barras (graves → agudos)" : "Espectro pre-EQ en barras (graves → agudos)")
                }
                if model.holdPeaks { HStack(spacing: 6) { RoundedRectangle(cornerRadius: 1).fill(Theme.textSoft).frame(width: 12, height: 3); Text("Pico reciente") } }
            case .neon:
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(LinearGradient(gradient: Neon.sweep, startPoint: .leading, endPoint: .trailing)).frame(width: 20, height: 3)
                    Text("Curva de EQ")
                }
                HStack(spacing: 6) {
                    HStack(spacing: 2) { ForEach(0..<4, id: \.self) { i in Rectangle().fill([Neon.magenta, Neon.violet, Neon.violet, Neon.blue][i]).frame(width: 4, height: 4) } }
                    Text(model.showPost ? "Espectro post-EQ (espejado desde 0 dB)" : "Espectro pre-EQ (espejado desde 0 dB)")
                }
            }
        }
    }
}

/// Tema claro/oscuro/automático y ventana translúcida con su opacidad.
private struct AppearancePopover: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 16) {
            Text("Apariencia").font(.system(size: 15, weight: .semibold))

            VStack(alignment: .leading, spacing: 8) {
                SectionLabel("Tema")
                Picker("", selection: $model.theme) {
                    Text("Oscuro").tag(AppTheme.dark)
                    Text("Claro").tag(AppTheme.light)
                    Text("Automático").tag(AppTheme.system)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .help("Automático sigue el modo claro u oscuro de macOS")
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Ventana translúcida").font(.system(size: 13, weight: .medium))
                        Text("Deja ver lo que hay detrás, como la Terminal").font(.system(size: 11)).foregroundStyle(Theme.dim)
                    }
                    Spacer(minLength: 8)
                    SwitchToggle(isOn: $model.translucent)
                }
                if model.translucent {
                    HStack {
                        SectionLabel("Opacidad")
                        Spacer()
                        Text("\(Int((model.windowOpacity * 100).rounded())) %").font(Theme.mono)
                    }
                    Slider(value: $model.windowOpacity, in: 0.3...0.95, step: 0.05)
                        .controlSize(.small)
                        .tint(Theme.accent)
                        .help("Menos opacidad = más transparente. El texto y los controles siempre quedan opacos.")
                }
            }
        }
        .padding(18)
        .frame(width: 300)
        .background(Theme.panel)
        .foregroundStyle(Theme.text)
    }
}
