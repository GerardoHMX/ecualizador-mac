import SwiftUI

/// Los cuatro bloques de sonido independientes: Ecualizador, Efectos de sonido, Audio espacial y Mejoras.
struct SoundControls: View {
    let width: CGFloat

    var body: some View {
        if width >= 760 {
            // Dos columnas independientes: al colapsar una tarjeta, la de abajo sube.
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 12) { EqualizerCard(); SpatialCard() }
                VStack(spacing: 12) { SoundEffectsCard(); EnhancementsCard() }
            }
        } else {
            VStack(spacing: 12) {
                EqualizerCard()
                SoundEffectsCard()
                SpatialCard()
                EnhancementsCard()
            }
        }
    }
}

// MARK: - Piezas comunes

/// Tarjeta de un bloque de sonido. Colapsada sólo oculta los controles: el interruptor sigue
/// visible y un indicador dice si está en uso y con qué ajuste.
private struct SoundCard<Content: View>: View {
    let section: SectionKey
    let icon: String
    let title: String
    let subtitle: String
    /// Ajuste actual en pocas palabras (se ve con la tarjeta colapsada).
    let summary: String
    @Binding var isOn: Bool
    var tint: Color = Theme.accent
    let toggleHelp: String
    @ViewBuilder var content: Content
    @AppStorage private var collapsed: Bool

    init(section: SectionKey, icon: String, title: String, subtitle: String, summary: String, isOn: Binding<Bool>,
         tint: Color = Theme.accent, toggleHelp: String, @ViewBuilder content: () -> Content) {
        self.section = section; self.icon = icon; self.title = title; self.subtitle = subtitle
        self.summary = summary; _isOn = isOn; self.tint = tint; self.toggleHelp = toggleHelp
        self.content = content()
        _collapsed = AppStorage(wrappedValue: false, section.storageKey)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 32, height: 32)
                    .background(isOn ? tint.opacity(0.18) : Theme.chip, in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(isOn ? tint : Theme.dim)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    if collapsed {
                        StatusPill(active: isOn, text: isOn ? "En uso · \(summary)" : "Apagado", tint: tint)
                    } else {
                        Text(subtitle).font(.system(size: 11)).foregroundStyle(Theme.dim)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .layoutPriority(-1)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { withAnimation(.easeInOut(duration: 0.2)) { collapsed.toggle() } }
                Spacer(minLength: 8)
                SwitchToggle(isOn: $isOn, tint: tint).help(toggleHelp)
                CollapseButton(collapsed: $collapsed)
            }
            if !collapsed {
                content
                    .opacity(isOn ? 1 : 0.55)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .panel(highlight: collapsed && isOn ? tint : nil)
    }
}

struct ParamSlider: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let text: String
    var tint: Color = Theme.accent
    let help: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionLabel(label)
                Spacer(minLength: 8)
                Text(text).font(Theme.mono).foregroundStyle(Theme.textSoft).fixedSize()
            }
            Slider(value: $value, in: range)
                .tint(tint)
                .controlSize(.small)
                .help(help)
        }
    }
}

private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }

// MARK: - 1. Ecualizador (género musical)

private struct EqualizerCard: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let current = Presets.all.first { $0.id == model.settings.presetID }
        SoundCard(section: .ecualizador, icon: "slider.vertical.3", title: "Ecualizador", subtitle: "Curva según el género musical",
                  summary: model.autoGenre ? "Automático · \(model.presetName)" : model.presetName,
                  isOn: $model.eqEnabled, toggleHelp: "Encender/apagar el ecualizador (bandas y tono)") {
            VStack(alignment: .leading, spacing: 10) {
                AutoGenreRow()
                Picker("", selection: Binding(get: { model.isAdvanced ? "advanced" : model.settings.presetID },
                                              set: { if $0 != "advanced" { model.applyPreset($0) } })) {
                    if model.isAdvanced { Text("Avanzado (bandas libres)").tag("advanced") }
                    ForEach(PresetGroup.allCases, id: \.self) { g in
                        Section(g.rawValue) {
                            ForEach(Presets.all.filter { $0.group == g }) { Text($0.name).tag($0.id) }
                        }
                    }
                    if model.settings.presetID == "custom" { Text("Personalizado").tag("custom") }
                }
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .help("Cargar un ajuste predefinido")

                Text(model.isAdvanced ? "Modo avanzado: bandas libres. Elegir un preset o género vuelve a 10 bandas (tus bandas avanzadas se guardan)."
                     : current?.desc.isEmpty == false ? current!.desc
                     : (model.settings.presetID == "custom" ? "Curva personalizada: ajústala en la gráfica o en las bandas." : "Ajuste general."))
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                SectionLabel("Géneros")
                FlowLayout(spacing: 4) {
                    ForEach(Presets.genres) { p in
                        Button(p.name) { model.applyPreset(p.id) }
                            .buttonStyle(ChipStyle(selected: !model.isAdvanced && model.settings.presetID == p.id, compact: true))
                            .help(p.desc)
                    }
                }
            }
        }
    }
}

/// Interruptor del modo automático y lo que detectó.
private struct AutoGenreRow: View {
    @Environment(EQModel.self) private var model
    @Environment(AudioController.self) private var controller

    var body: some View {
        @Bindable var model = model
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "waveform.badge.magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(model.autoGenre ? Theme.accent : Theme.dim)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text("Automático según la música").font(.system(size: 13, weight: .medium))
                Text(status).font(.system(size: 11)).foregroundStyle(model.autoGenre && model.detected != nil ? Theme.green : Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .layoutPriority(-1)
            Spacer(minLength: 8)
            SwitchToggle(isOn: $model.autoGenre)
                .help("Detecta el tipo de música que suena y elige el preset (análisis local, aproximado)")
        }
        .padding(10)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(model.autoGenre ? Theme.accent.opacity(0.5) : Theme.border))
        .help(model.autoGenre && model.detected?.ranking.isEmpty == false ? "Candidatos: " + model.detected!.ranking : "")
    }

    private var status: String {
        guard model.autoGenre else { return "Elige el preset según lo que suena" }
        guard controller.isRunning else { return "En espera: el audio no se está interceptando" }
        guard let d = model.detected else { return "Escuchando…" }
        return "Detectado: \(d.label) · \(d.reason)"
    }
}

// MARK: - 2. Efectos de sonido (entorno acústico)

private struct SoundEffectsCard: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let fx = model.effects
        SoundCard(section: .efectos, icon: "hifispeaker.2", title: "Efectos de sonido", subtitle: "Surround: entorno acústico simulado",
                  summary: "\(fx.environment.label) · \(percent(fx.intensity))",
                  isOn: $model.effects.enabled, tint: Theme.blue, toggleHelp: "Encender/apagar el entorno acústico") {
            VStack(alignment: .leading, spacing: 10) {
                FlowLayout(spacing: 4) {
                    ForEach(AcousticEnvironment.allCases) { e in
                        Button { model.setEnvironment(e) } label: {
                            Label(e.label, systemImage: e.icon)
                        }
                        .buttonStyle(ChipStyle(selected: fx.enabled && fx.environment == e, compact: true))
                        .help(e.desc)
                    }
                }
                Text(fx.environment.desc)
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                ParamSlider(label: "Intensidad", value: $model.effects.intensity, range: 0...1,
                            text: percent(fx.intensity), tint: Theme.blue,
                            help: "Cantidad de ambiente: 50 % es el valor natural del entorno")
                ParamSlider(label: "Amplitud estéreo", value: $model.effects.width, range: 0.5...2,
                            text: percent(fx.width), tint: Theme.blue,
                            help: "Abre o cierra la imagen estéreo alrededor del oyente")
            }
        }
    }
}

// MARK: - 3. Audio espacial

private struct SpatialCard: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let sp = model.spatial
        SoundCard(section: .espacial, icon: "headphones", title: "Audio espacial", subtitle: "Sonido 3D: dirección, altura y profundidad",
                  summary: SpatialPreset.allCases.first(where: model.matchesSpatialPreset)?.label ?? "Personalizado",
                  isOn: $model.spatial.enabled, tint: Theme.green, toggleHelp: "Encender/apagar el audio espacial") {
            VStack(alignment: .leading, spacing: 10) {
                FlowLayout(spacing: 4) {
                    ForEach(SpatialPreset.allCases) { p in
                        Button(p.label) { model.applySpatialPreset(p) }
                            .buttonStyle(ChipStyle(selected: sp.enabled && model.matchesSpatialPreset(p), compact: true))
                    }
                }
                HStack(alignment: .top, spacing: 14) {
                    SpatialDiagram(settings: sp)
                        .frame(width: 112, height: 112)
                        .help("Vista superior: posición de los altavoces virtuales alrededor de tu cabeza")
                    VStack(spacing: 8) {
                        ParamSlider(label: "Dirección", value: $model.spatial.azimuth, range: 10...90,
                                    text: "±\(Int(sp.azimuth.rounded()))°", tint: Theme.green,
                                    help: "Ángulo de los altavoces virtuales: más grande = sonido más a los lados")
                        ParamSlider(label: "Altura", value: $model.spatial.elevation, range: -30...45,
                                    text: (sp.elevation >= 0.5 ? "+" : "") + "\(Int(sp.elevation.rounded()))°", tint: Theme.green,
                                    help: "Eleva o baja la fuente respecto a tus oídos")
                        ParamSlider(label: "Profundidad", value: $model.spatial.depth, range: 0...1,
                                    text: percent(sp.depth), tint: Theme.green,
                                    help: "Distancia: más profundidad aleja el sonido y añade reflexiones")
                    }
                }
                Label("Diseñado para audífonos", systemImage: "info.circle")
                    .font(.system(size: 11)).foregroundStyle(Theme.dim)
            }
        }
    }
}

/// Vista superior de la cabeza con los altavoces virtuales.
private struct SpatialDiagram: View {
    let settings: SpatialSettings

    var body: some View {
        Canvas { ctx, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let maxR = min(size.width, size.height) / 2 - 8
            let r = 22 + (maxR - 22) * CGFloat(settings.depth)

            ctx.fill(Path(ellipseIn: CGRect(x: 0, y: 0, width: size.width, height: size.height)), with: .color(Theme.field))
            for k in [0.45, 0.75, 1.0] {
                let rr = maxR * k
                ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: 2 * rr, height: 2 * rr)),
                           with: .color(Theme.border), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }

            // Cabeza mirando hacia arriba (al frente)
            var nose = Path()
            nose.move(to: CGPoint(x: c.x - 4, y: c.y - 9)); nose.addLine(to: CGPoint(x: c.x, y: c.y - 15)); nose.addLine(to: CGPoint(x: c.x + 4, y: c.y - 9))
            ctx.fill(nose, with: .color(Theme.textSoft))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 10, y: c.y - 11, width: 20, height: 22)), with: .color(Theme.textSoft))
            ctx.fill(Path(roundedRect: CGRect(x: c.x - 13, y: c.y - 4, width: 4, height: 8), cornerRadius: 2), with: .color(Theme.dim))
            ctx.fill(Path(roundedRect: CGRect(x: c.x + 9, y: c.y - 4, width: 4, height: 8), cornerRadius: 2), with: .color(Theme.dim))

            // Altavoces virtuales: tamaño según altura
            let dot = 9 + 5 * CGFloat(settings.elevation / 45)
            for s in [-1.0, 1.0] {
                let a = s * settings.azimuth * .pi / 180
                let p = CGPoint(x: c.x + r * CGFloat(sin(a)), y: c.y - r * CGFloat(cos(a)))
                var line = Path(); line.move(to: c); line.addLine(to: p)
                ctx.stroke(line, with: .color(Theme.green.opacity(0.35)), lineWidth: 1)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - dot / 2, y: p.y - dot / 2, width: dot, height: dot)),
                         with: .color(Theme.green.opacity(settings.enabled ? 1 : 0.5)))
            }
        }
    }
}

// MARK: - 4. Mejoras de audio

private struct EnhancementsCard: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let en = model.enhance
        SoundCard(section: .mejoras, icon: "wand.and.stars", title: "Mejoras de audio", subtitle: "Refuerzos adicionales del sonido",
                  summary: summary(en),
                  isOn: $model.enhance.enabled, tint: Theme.purple, toggleHelp: "Encender/apagar las mejoras") {
            VStack(alignment: .leading, spacing: 8) {
                row("Refuerzo de graves", $model.enhance.bass, en.bass, "Más cuerpo y pegada en los graves")
                row("Claridad", $model.enhance.clarity, en.clarity, "Más presencia y brillo en los agudos")
                row("Voces y diálogos", $model.enhance.dialog, en.dialog, "Realza las voces del centro sobre la música y los efectos")
                row("Modo nocturno", $model.enhance.night, en.night, "Comprime el rango dinámico: sube lo suave y controla lo fuerte")
            }
        }
    }

    private func summary(_ en: EnhancementSettings) -> String {
        let on = [("Graves", en.bass), ("Claridad", en.clarity), ("Voces", en.dialog), ("Nocturno", en.night)]
            .filter { $0.1 >= 0.01 }.map(\.0)
        return on.isEmpty ? "Sin refuerzos" : on.joined(separator: ", ")
    }

    private func row(_ label: String, _ v: Binding<Double>, _ value: Double, _ help: String) -> some View {
        ParamSlider(label: label, value: v, range: 0...1,
                    text: value < 0.01 ? "Apagado" : percent(value), tint: Theme.purple, help: help)
    }
}
