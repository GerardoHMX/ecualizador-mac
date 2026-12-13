import SwiftUI

struct ContentView: View {
    @Environment(EQModel.self) private var model
    @Environment(Updater.self) private var updater
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar()
            Divider().overlay(Theme.border)
            GeometryReader { g in
                ScrollView {
                    layout(width: g.size.width - 32)
                        .padding(16)
                }
            }
        }
        .background(background)
        .environment(\.surfaceOpacity, model.surfaceOpacity)
        .foregroundStyle(Theme.text)
        .frame(minWidth: 760, minHeight: 600)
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

    /// Distribución según el ancho disponible: 3 columnas, 2 columnas o una sola.
    @ViewBuilder
    private func layout(width w: CGFloat) -> some View {
        if w >= 1310 {
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) {
                    SourcesPanel()
                    AutomationPanel()
                }
                .frame(width: 270)
                MainColumn(width: w - 270 - 300 - 32)
                LevelPanel().frame(width: 300)
            }
        } else if w >= 880 {
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) {
                    SourcesPanel()
                    LevelPanel()
                    AutomationPanel()
                }
                .frame(width: 290)
                MainColumn(width: w - 290 - 16)
            }
        } else {
            VStack(spacing: 16) {
                MainColumn(width: w)
                HStack(alignment: .top, spacing: 16) {
                    VStack(spacing: 16) {
                        SourcesPanel()
                        AutomationPanel()
                    }
                    LevelPanel()
                }
            }
        }
    }
}

private struct MainColumn: View {
    let width: CGFloat

    var body: some View {
        VStack(spacing: 12) {
            Toolbar()
            GraphView().frame(height: 330)
            Legend()
            SoundControls(width: width)
            BandStrip()
            if width >= 760 {
                HStack(alignment: .top, spacing: 12) {
                    BandDetail()
                    ToneView().frame(width: 300)
                }
            } else {
                BandDetail()
                ToneView()
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct HeaderBar: View {
    @Environment(EQModel.self) private var model
    @Environment(AudioController.self) private var controller
    @Environment(\.surfaceOpacity) private var surfaceOpacity
    @State private var confirmReset = false
    @State private var showAppearance = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { title; Spacer(minLength: 8); UpdateChip(); VolumeControl(); ab; reset; bypass; power; more }
            VStack(spacing: 8) {
                HStack(spacing: 14) { title; Spacer(minLength: 8); UpdateChip(); bypass; power; more }
                HStack(spacing: 14) { VolumeControl(); Spacer(minLength: 8); ab; reset }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Theme.header.opacity(surfaceOpacity))
    }

    private var title: some View {
        HStack(spacing: 14) {
            Image(systemName: "slider.vertical.3").font(.system(size: 18)).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Ecualizador").font(.system(size: 15, weight: .bold))
                Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.muted)
                    .lineLimit(1).truncationMode(.middle)
                    .help(subtitle)
            }
        }
        .layoutPriority(-1)
    }

    private var ab: some View {
        HStack(spacing: 4) {
            Button("A") { model.switchAB(to: .a) }.buttonStyle(ChipStyle(selected: model.ab == .a))
                .help("Ajuste A. A y B guardan dos versiones del ecualizador para compararlas mientras suena la música. Alterna con \(Hotkeys.modifiersSymbol)C.")
            Button("B") { model.switchAB(to: .b) }.buttonStyle(ChipStyle(selected: model.ab == .b))
                .help("Ajuste B. La primera vez empieza como copia de A: cámbialo y compara. Alterna con \(Hotkeys.modifiersSymbol)C.")
        }
    }

    private var reset: some View {
        Button {
            confirmReset = true
        } label: {
            Label("Restablecer", systemImage: "arrow.counterclockwise")
        }
        .buttonStyle(ChipStyle())
        .help("Volver todo el sonido a los valores de fábrica")
        .confirmationDialog("¿Restablecer todo?", isPresented: $confirmReset) {
            Button("Restablecer todo", role: .destructive) { model.resetAll() }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("El ecualizador, los efectos de sonido, el audio espacial, las mejoras, el volumen (general y de cada app), el balance y el objetivo de nivel vuelven a sus valores de fábrica. Se conservan «Igualar sonoridad», el limitador, las apps interceptadas y la salida de audio.")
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

    private var more: some View {
        Menu {
            Button("Apariencia…", systemImage: "paintpalette") { showAppearance = true }
            Divider()
            Button("Colapsar todas las secciones", systemImage: "rectangle.compress.vertical") { SectionKey.setAll(collapsed: true) }
            Button("Expandir todas las secciones", systemImage: "rectangle.expand.vertical") { SectionKey.setAll(collapsed: false) }
            Divider()
            Button("Buscar actualizaciones…", systemImage: "arrow.down.circle") { AppState.shared.updater.checkFromMenu() }
            Button("Desinstalar Ecualizador…", systemImage: "trash") { Uninstaller.confirmAndUninstall() }
        } label: {
            Image(systemName: "ellipsis.circle").font(.system(size: 15))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Más opciones")
        .popover(isPresented: $showAppearance, arrowEdge: .bottom) { AppearancePopover() }
    }

    private var subtitle: String {
        let what = model.systemWide ? "todo el sistema" : "\(model.selectedApps.count) apps"
        return controller.isRunning ? "Interceptando \(what) → \(controller.outputName)" : "Sin interceptar"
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

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { mode; range; Spacer(minLength: 16); analyzer }
            VStack(alignment: .leading, spacing: 8) { HStack(spacing: 16) { mode; range }; analyzer }
            VStack(alignment: .leading, spacing: 8) { mode; range; analyzer }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
            HStack(spacing: 6) { RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 16, height: 3); Text("Curva de EQ") }
            HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(Theme.blue).frame(width: 12, height: 12); Text("Espectro post-EQ") }
            HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x5B6472)).frame(width: 12, height: 12); Text("Espectro pre-EQ") }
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
