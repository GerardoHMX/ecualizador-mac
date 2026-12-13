import SwiftUI

// MARK: - Fuentes / salida

struct SourcesPanel: View {
    @Environment(EQModel.self) private var model
    @Environment(SourceCatalog.self) private var catalog
    @Environment(AudioController.self) private var controller
    @AppStorage(SectionKey.fuentes.storageKey) private var collapsed = false

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 14) {
            CollapsibleHeader(title: "Fuentes interceptadas", collapsed: $collapsed,
                              active: controller.isRunning, summary: summary, tint: statusTint)
            if !collapsed { content }
        }
        .panel(highlight: collapsed && controller.isRunning ? Theme.green : nil)
    }

    private var summary: String {
        var what = model.systemWide ? "Todo el sistema" : "\(model.selectedApps.count) apps"
        let custom = model.customVolumeKeys.count
        if custom > 0 { what += " · \(custom) con volumen propio" }
        switch controller.state {
        case .running: return "Procesando · \(what) → \(controller.outputName)"
        case .stopped: return "Iniciando…"
        case .idle(let reason): return "En pausa · \(reason)"
        case .failed: return "Error: ábrela para reintentar"
        }
    }

    private var statusTint: Color {
        if case .failed = controller.state { return Theme.red }
        return Theme.green
    }

    @ViewBuilder
    private var content: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "speaker.wave.3.fill")
                    .frame(width: 30, height: 30)
                    .background(Theme.textSoft, in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(Theme.panel)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Todo el sistema").font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text(model.systemWide ? "Ecualizando todas las apps" : "Sólo las apps elegidas")
                        .font(.system(size: 11)).foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                SwitchToggle(isOn: $model.systemWide).help("Ecualizar todo el audio del Mac")
            }

            ScrollView {
                VStack(spacing: 10) {
                    if catalog.apps.isEmpty {
                        Text("Ninguna app está usando audio todavía. Reproduce algo en Safari, Chrome, Spotify…")
                            .font(.system(size: 12)).foregroundStyle(Theme.dim)
                    }
                    ForEach(catalog.apps) { app in
                        let on = model.systemWide || model.selectedApps.contains(app.key)
                        VStack(alignment: .leading, spacing: 4) {
                            AppRow(app: app, on: on, locked: model.systemWide) { on in
                                if on { model.selectedApps.insert(app.key) } else { model.selectedApps.remove(app.key) }
                            }
                            // Sólo en apps que suenan o ya tienen volumen propio, para no llenar la lista.
                            if on && (app.isPlaying || model.hasCustomVolume(app.key)) {
                                AppVolumeRow(key: app.key, name: app.name)
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 380)
            if !model.customVolumeKeys.isEmpty {
                Button("Todas las apps al 100 %") { model.resetAppVolumes() }
                    .buttonStyle(ChipStyle(compact: true))
                    .help("Quitar el volumen propio de cada app")
            }

            Divider().overlay(Theme.border)
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Salida")
                Picker("", selection: $model.outputUID) {
                    Text("Predeterminada del sistema").tag("")
                    ForEach(catalog.outputs) { Text($0.name).tag($0.uid) }
                }
                .labelsHidden()
                .help("Dispositivo de salida")
                if let out = catalog.output(for: model.outputUID), !out.hasHardwareVolume {
                    Label("\(out.connection ?? "Esta salida") sin volumen en macOS: usa el volumen de Ecualizador (hasta 200 %)",
                          systemImage: "speaker.wave.2")
                        .font(.system(size: 11)).foregroundStyle(Theme.blue)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            StatusBox()
        }
    }
}

private struct AppRow: View {
    let app: AudioApp
    let on: Bool
    let locked: Bool
    let set: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let icon = app.icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "app.fill").resizable().foregroundStyle(Theme.dim)
                }
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(on ? (app.isPlaying ? "Ecualizando · reproduciendo" : "Ecualizando · en silencio")
                        : (app.isPlaying ? "Reproduciendo · sin procesar" : "Sin procesar"))
                    .font(.system(size: 11))
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(on && app.isPlaying ? Theme.green : Theme.dim)
            }
            Spacer(minLength: 4)
            SwitchToggle(isOn: Binding(get: { on }, set: set))
                .disabled(locked)
                .help(locked ? "Desactiva «Todo el sistema» para elegir apps" : "Activar/desactivar EQ en esta app")
        }
    }
}

/// Volumen propio de una app: silencio, deslizador 0–100 % y porcentaje. Doble clic = 100 %.
private struct AppVolumeRow: View {
    @Environment(EQModel.self) private var model
    let key: String
    let name: String

    var body: some View {
        let v = model.appVolume(key)
        let muted = model.isAppMuted(key)
        let custom = model.hasCustomVolume(key)
        HStack(spacing: 6) {
            Button { model.toggleAppMute(key) } label: {
                Image(systemName: muted || v < 0.005 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 10))
                    .frame(width: 18, height: 18)
                    .foregroundStyle(muted ? Theme.red : (custom ? Theme.accent : Theme.dim))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(muted ? "Quitar silencio a \(name)" : "Silenciar \(name)")
            Slider(value: Binding(get: { v }, set: { model.setAppVolume(key, $0 > 0.97 ? 1 : $0) }), in: 0...1)
                .controlSize(.mini)
                .tint(custom ? Theme.accent : Theme.dim)
                .help("Volumen de \(name) · doble clic en el porcentaje = 100 %")
            Text(muted ? "Mudo" : "\(Int((v * 100).rounded())) %")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(custom ? Theme.accent : Theme.dim)
                .frame(width: 38, alignment: .trailing)
                .onTapGesture(count: 2) { model.setAppVolume(key, 1); if model.isAppMuted(key) { model.toggleAppMute(key) } }
        }
        .padding(.leading, 38)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Volumen de \(name)")
        .accessibilityValue(muted ? "Silenciada" : "\(Int((v * 100).rounded())) por ciento")
    }
}

private struct StatusBox: View {
    @Environment(AudioController.self) private var controller

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch controller.state {
            case .running:
                Label("Procesando", systemImage: "circle.fill").foregroundStyle(Theme.green)
                    .font(.system(size: 12, weight: .semibold)).labelStyle(DotLabel())
                Text("Core Audio Process Tap → \(controller.outputName)")
                Text(String(format: "%.0f kHz · 32-bit float · búfer %.1f ms", controller.sampleRate / 1000, controller.latencyMs))
            case .stopped:
                Text("Iniciando…")
            case .idle(let reason):
                Label("En pausa", systemImage: "circle.fill").foregroundStyle(Theme.accent)
                    .font(.system(size: 12, weight: .semibold)).labelStyle(DotLabel())
                Text(reason)
            case .failed(let msg):
                Label("Error", systemImage: "circle.fill").foregroundStyle(Theme.red)
                    .font(.system(size: 12, weight: .semibold)).labelStyle(DotLabel())
                Text(msg)
                Button("Reintentar") { controller.retry() }
                    .buttonStyle(ChipStyle(compact: true))
                    .help("Volver a crear la captura de audio")
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(Theme.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.border))
    }
}

private struct DotLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) { configuration.icon.font(.system(size: 7)); configuration.title }
    }
}

// MARK: - Tira de bandas (barras)

struct BandStrip: View {
    @Environment(EQModel.self) private var model
    @State private var stripPosition: Int?
    @Environment(\.surfaceOpacity) private var surfaceOpacity
    @AppStorage(SectionKey.bandas.storageKey) private var collapsed = false

    var body: some View {
        let active = model.eqEnabled
        VStack(alignment: .leading, spacing: 0) {
            CollapsibleHeader(title: "Bandas", collapsed: $collapsed, active: active,
                              summary: active ? "En uso · \(model.presetName)" : "Ecualizador apagado", tint: Theme.accent)
                .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, collapsed ? 10 : 0)
            if !collapsed { strip }
        }
        .background(Theme.panel.opacity(surfaceOpacity), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(collapsed && active ? Theme.accent.opacity(0.55) : Theme.border))
    }

    private var strip: some View {
        let bands = model.viewBands
        let sel = model.selectedIndex
        let r = model.range
        // Con muchas bandas (modo avanzado) no caben todas: barra de desplazamiento visible y la tira
        // se mueve sola hasta la banda seleccionada (la recién agregada o la que tocas en la gráfica).
        return ScrollView(.horizontal, showsIndicators: true) {
            HStack(spacing: 8) {
                ForEach(Array(bands.enumerated()), id: \.offset) { i, b in
                    VStack(spacing: 6) {
                        Button { model.selected = i } label: {
                            Text("\(i + 1)").font(.system(size: 12, weight: .bold))
                                .frame(width: 26, height: 26)
                                .background(Theme.band(i), in: Circle())
                                .foregroundStyle(Theme.onColor)
                        }
                        .buttonStyle(.plain)
                        .help("Seleccionar banda")
                        Text(b.type.hasGain ? formatDB(b.gain) : "—").font(Theme.mono)
                        VFader(value: Binding(get: { clamp(b.gain, -r, r) }, set: { model.setGain(i, $0) }),
                               range: -r...r, color: Theme.band(i), enabled: b.type.hasGain)
                            .frame(height: 130)
                            .help("Ganancia de la banda · doble clic = 0 dB")
                        Text(formatFrequency(b.freq)).font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.textSoft)
                    }
                    .frame(width: 66)
                    .padding(.vertical, 10)
                    .background(i == sel ? Theme.selectedBG : Theme.field, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(i == sel ? Theme.band(i) : Theme.border))
                    .opacity(b.enabled ? 1 : 0.5)
                    .onTapGesture { model.selected = i }
                    .id(i)
                }
                if model.isAdvanced {
                    Button { model.addBand() } label: {
                        VStack(spacing: 6) {
                            Image(systemName: "plus").font(.system(size: 16, weight: .semibold))
                            Text("Agregar").font(.system(size: 11))
                            Text("\(model.settings.advancedBands.count)/\(advancedMaxBands)").font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Theme.dim)
                        }
                        .frame(width: 66, height: 214)
                        .foregroundStyle(model.canAddBand ? Theme.textSoft : Theme.dim)
                        .background(Theme.field, in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.canAddBand)
                    .help(model.canAddBand ? "Agregar una banda en el hueco más grande de la curva" : "Máximo \(advancedMaxBands) bandas")

                }
            }
            .scrollTargetLayout()
            .padding(12)
            .padding(.bottom, 4)   // espacio para la barra de desplazamiento
        }
        // Sólo mueve esta tira (scrollTo movía también la ventana entera).
        .scrollPosition(id: $stripPosition, anchor: .center)
        .onChange(of: model.selectedIndex) { _, i in
            withAnimation(.easeInOut(duration: 0.25)) { stripPosition = i }
        }
        .onChange(of: bands.count) { _, _ in
            withAnimation(.easeInOut(duration: 0.25)) { stripPosition = model.selectedIndex }
        }
    }
}

// MARK: - Banda seleccionada

struct BandDetail: View {
    @Environment(EQModel.self) private var model
    @AppStorage(SectionKey.banda.storageKey) private var collapsed = false

    var body: some View {
        let i = model.selectedIndex
        let b = model.selectedBand
        let color = Theme.band(i)
        let r = model.range

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Circle().fill(color).frame(width: 14, height: 14)
                Text("Banda \(i + 1) · \(formatFrequency(b.freq))" + (model.isAdvanced ? " · \(b.type.short)" : ""))
                    .font(.system(size: 15, weight: .semibold))
                    .lineLimit(1)
                    .layoutPriority(-1)
                Spacer(minLength: 8)
                Button("Todo a 0 dB") { model.resetGains() }
                    .buttonStyle(ChipStyle())
                    .help(model.isAdvanced ? "Poner todas las bandas en 0 dB" : "Poner las 10 bandas en 0 dB")
                CollapseButton(collapsed: $collapsed)
            }
            if collapsed {
                StatusPill(active: model.eqEnabled,
                           text: "\(formatDB(b.gain)) dB · Q \(String(format: "%.2f", b.q))" + (model.eqEnabled ? "" : " · ecualizador apagado"),
                           tint: color)
            } else if model.isAdvanced {
                AdvancedBandEditor(i: i, b: b, color: color, r: r)
            } else {
                detail(i: i, b: b, color: color, r: r)
            }
        }
        .panel()
    }

    @ViewBuilder
    private func detail(i: Int, b: Band, color: Color, r: Double) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // Banda (frecuencias ISO fijas)
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Banda")
                FlowLayout(spacing: 4) {
                    ForEach(Array(graphicFrequencies.enumerated()), id: \.offset) { k, f in
                        Button(f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))") { model.selected = k }
                            .buttonStyle(ChipStyle(selected: k == i, compact: true))
                            .help("Editar la banda de \(formatFrequency(f))")
                    }
                }
            }

            // Ganancia
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionLabel("Ganancia · ±\(Int(r)) dB")
                    Spacer()
                    NumberField(value: b.gain, digits: 1, unit: "dB", disabled: false, help: "Escribe la ganancia") { v in
                        if (-r...r).contains(v) { model.updateBand(i) { $0.gain = v } }
                    }
                }
                Slider(value: Binding(get: { clamp(b.gain, -r, r) }, set: { model.setGain(i, $0) }), in: -r...r)
                    .tint(color)
                    .help("Ganancia de la banda")
            }

            // Q global
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionLabel("Q global · \(String(format: "%.2f", Biquad.octaves(forQ: b.q))) oct")
                    Spacer()
                    NumberField(value: b.q, digits: 2, unit: "Q", disabled: false, help: "Escribe el factor Q") { v in
                        if (0.1...18).contains(v) { model.updateBand(i) { $0.q = v } }
                    }
                }
                Slider(value: Binding(get: { log(b.q / 0.1) / log(180) },
                                      set: { p in model.updateBand(i) { $0.q = (0.1 * pow(180, p) * 100).rounded() / 100 } }),
                       in: 0...1)
                    .tint(color)
                    .help("Ancho de las 10 bandas: bajo = ancho, alto = estrecho")
                FlowLayout(spacing: 4) {
                    Text("Ancho ← Q → Estrecho").font(.system(size: 11)).foregroundStyle(Theme.dim).padding(.trailing, 4)
                    ForEach([0.71, 1, 1.41, 2, 4], id: \.self) { q in
                        Button(q == q.rounded() ? "\(Int(q))" : String(q)) { model.updateBand(i) { $0.q = q } }
                            .buttonStyle(ChipStyle(selected: abs(b.q - q) < 0.005, compact: true))
                            .help("Usar este Q")
                    }
                }
            }
        }
    }
}

/// Edición de una banda del modo avanzado: tipo de filtro, frecuencia, ganancia, Q propio, activa y eliminar.
private struct AdvancedBandEditor: View {
    @Environment(EQModel.self) private var model
    let i: Int
    let b: Band
    let color: Color
    let r: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Lista de bandas
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Bandas · \(model.settings.advancedBands.count)/\(advancedMaxBands)")
                FlowLayout(spacing: 4) {
                    ForEach(Array(model.viewBands.enumerated()), id: \.element.id) { k, band in
                        Button(shortFreq(band.freq)) { model.selected = k }
                            .buttonStyle(ChipStyle(selected: k == i, compact: true))
                            .opacity(band.enabled ? 1 : 0.5)
                            .help("Banda \(k + 1): \(band.type.label) en \(formatFrequency(band.freq))")
                    }
                    Button { model.addBand() } label: { Label("Agregar", systemImage: "plus") }
                        .buttonStyle(ChipStyle(compact: true))
                        .disabled(!model.canAddBand)
                        .help(model.canAddBand ? "Agregar una banda" : "Máximo \(advancedMaxBands) bandas")
                }
            }

            // Tipo, activa y eliminar
            HStack(spacing: 10) {
                Picker("", selection: Binding(get: { b.type }, set: { t in model.updateBand(i) { $0.type = t } })) {
                    ForEach(FilterType.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                .frame(maxWidth: 200)
                .help("Tipo de filtro")
                Spacer(minLength: 4)
                Text("Activa").font(.system(size: 12)).foregroundStyle(Theme.muted)
                SwitchToggle(isOn: Binding(get: { b.enabled }, set: { on in model.updateBand(i) { $0.enabled = on } }))
                    .help("Escuchar sin esta banda, sin borrarla")
                Button { model.removeBand(i) } label: { Image(systemName: "trash") }
                    .buttonStyle(ChipStyle(compact: true))
                    .disabled(model.settings.advancedBands.count <= 1)
                    .help("Eliminar esta banda")
            }

            // Frecuencia (escala logarítmica 20 Hz – 20 kHz)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionLabel("Frecuencia")
                    Spacer()
                    NumberField(value: b.freq, digits: 0, unit: "Hz", disabled: false, help: "Escribe la frecuencia (20–20000 Hz)") { v in
                        if (20...20000).contains(v) { model.updateBand(i) { $0.freq = v } }
                    }
                }
                Slider(value: Binding(get: { log10(b.freq / 20) / 3 },
                                      set: { p in
                                          let f = 20 * pow(1000, p)
                                          model.updateBand(i) { $0.freq = f >= 1000 ? (f / 10).rounded() * 10 : f.rounded() }
                                      }), in: 0...1)
                    .tint(color)
                    .help("Frecuencia central o de corte")
            }

            // Ganancia (sólo campana y shelves)
            if b.type.hasGain {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        SectionLabel("Ganancia · ±\(Int(r)) dB")
                        Spacer()
                        NumberField(value: b.gain, digits: 1, unit: "dB", disabled: false, help: "Escribe la ganancia") { v in
                            if (-r...r).contains(v) { model.updateBand(i) { $0.gain = v } }
                        }
                    }
                    Slider(value: Binding(get: { clamp(b.gain, -r, r) }, set: { model.setGain(i, $0) }), in: -r...r)
                        .tint(color)
                        .help("Ganancia de la banda")
                }
            } else {
                Text(b.type == .notch ? "Notch: elimina una franja estrecha (útil contra zumbidos o resonancias)."
                                      : "Corte: deja pasar sólo \(b.type == .highPass ? "lo que está arriba" : "lo que está abajo") de la frecuencia; no tiene ganancia.")
                    .font(.system(size: 11)).foregroundStyle(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Q de esta banda
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionLabel("Q · \(String(format: "%.2f", Biquad.octaves(forQ: b.q))) oct")
                    Spacer()
                    NumberField(value: b.q, digits: 2, unit: "Q", disabled: false, help: "Escribe el factor Q") { v in
                        if (0.1...18).contains(v) { model.updateBand(i) { $0.q = v } }
                    }
                }
                Slider(value: Binding(get: { log(b.q / 0.1) / log(180) },
                                      set: { p in model.updateBand(i) { $0.q = (0.1 * pow(180, p) * 100).rounded() / 100 } }),
                       in: 0...1)
                    .tint(color)
                    .help("Ancho de esta banda: bajo = ancho, alto = estrecho")
                FlowLayout(spacing: 4) {
                    Text("Ancho ← Q → Estrecho").font(.system(size: 11)).foregroundStyle(Theme.dim).padding(.trailing, 4)
                    ForEach([0.5, 0.71, 1, 1.41, 2, 4, 8], id: \.self) { q in
                        Button(q == q.rounded() ? "\(Int(q))" : String(q)) { model.updateBand(i) { $0.q = q } }
                            .buttonStyle(ChipStyle(selected: abs(b.q - q) < 0.005, compact: true))
                            .help("Usar este Q")
                    }
                }
            }

            Button("Copiar la curva de 10 bandas") { model.copyGraphicToAdvanced() }
                .buttonStyle(ChipStyle(compact: true))
                .help("Reemplazar las bandas avanzadas por la curva actual del modo de 10 bandas")
        }
    }

    private func shortFreq(_ f: Double) -> String {
        f >= 1000 ? (f.truncatingRemainder(dividingBy: 1000) == 0 ? "\(Int(f / 1000))k" : String(format: "%.1fk", f / 1000)) : "\(Int(f.rounded()))"
    }
}

/// Campo numérico que confirma con Enter o al salir.
struct NumberField: View {
    let value: Double
    let digits: Int
    let unit: String
    let disabled: Bool
    let help: String
    let commit: (Double) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            TextField("", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .multilineTextAlignment(.trailing)
                .padding(.horizontal, 8)
                .frame(width: 84, height: 28)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(focused ? Theme.accent : Theme.chipBorder))
                .focused($focused)
                .disabled(disabled)
                .onSubmit { apply() }
                .onChange(of: focused) { _, f in if !f { apply() } }
                .help(help)
            Text(unit).font(.system(size: 12)).foregroundStyle(Theme.muted).frame(width: 20, alignment: .leading)
        }
        .onAppear { text = format(value) }
        .onChange(of: value) { _, v in if !focused { text = format(v) } }
    }

    private func format(_ v: Double) -> String { String(format: "%.\(digits)f", v) }

    private func apply() {
        if let v = Double(text.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: "−", with: "-")) { commit(v) }
        text = format(value)
    }
}

// MARK: - Tono

struct ToneView: View {
    @Environment(EQModel.self) private var model
    @AppStorage(SectionKey.tono.storageKey) private var collapsed = false

    var body: some View {
        let st = model.settings
        let shaped = st.bass != 0 || st.mid != 0 || st.treble != 0
        let active = model.eqEnabled && shaped
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Tono").font(.system(size: 15, weight: .semibold))
                Spacer(minLength: 8)
                Button("Restablecer") { model.settings.bass = 0; model.settings.mid = 0; model.settings.treble = 0 }
                    .buttonStyle(ChipStyle())
                    .help("Poner tono en 0 dB")
                CollapseButton(collapsed: $collapsed)
            }
            if collapsed {
                StatusPill(active: active,
                           text: shaped ? "\(active ? "En uso" : "Ecualizador apagado") · G \(formatDB(st.bass)) · M \(formatDB(st.mid)) · A \(formatDB(st.treble))"
                                        : "Plano (0 dB)",
                           tint: Theme.accent)
            } else {
                knobs
            }
        }
        .panel(highlight: collapsed && active ? Theme.accent : nil)
    }

    @ViewBuilder
    private var knobs: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                knob("Graves", "Shelf · 100 Hz", $model.settings.bass, Theme.band(0), "Graves: realza o atenúa bajo 100 Hz")
                knob("Medios", "Campana · 1 kHz", $model.settings.mid, Theme.band(1), "Medios: realza o atenúa alrededor de 1 kHz")
                knob("Agudos", "Shelf · 10 kHz", $model.settings.treble, Theme.band(4), "Agudos: realza o atenúa sobre 10 kHz")
            }
            Text("Macros rápidos que se suman a las bandas. La curva naranja ya los incluye. Arrastra hacia arriba/abajo; doble clic = 0.")
                .font(.system(size: 12)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func knob(_ label: String, _ sub: String, _ v: Binding<Double>, _ c: Color, _ help: String) -> some View {
        VStack(spacing: 4) {
            Knob(value: v, color: c).help(help)
            Text(label).font(.system(size: 13, weight: .semibold))
            Text(formatDB(v.wrappedValue) + " dB").font(Theme.mono).foregroundStyle(c)
            Text(sub).font(.system(size: 11)).foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }
}
