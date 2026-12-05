import SwiftUI

// MARK: - Fuentes / salida

struct SourcesPanel: View {
    @Environment(EQModel.self) private var model
    @Environment(SourceCatalog.self) private var catalog
    @Environment(AudioController.self) private var controller

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel("Fuentes interceptadas")
            HStack(spacing: 10) {
                Image(systemName: "speaker.wave.3.fill")
                    .frame(width: 30, height: 30)
                    .background(Color(hex: 0xC9D0DB), in: RoundedRectangle(cornerRadius: 8))
                    .foregroundStyle(Color(hex: 0x0B0D10))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Todo el sistema").font(.system(size: 13, weight: .medium))
                    Text(model.systemWide ? "Ecualizando todas las apps" : "Sólo las apps elegidas")
                        .font(.system(size: 11)).foregroundStyle(Theme.dim)
                }
                Spacer()
                SwitchToggle(isOn: $model.systemWide).help("Ecualizar todo el audio del Mac")
            }

            ScrollView {
                VStack(spacing: 10) {
                    if catalog.apps.isEmpty {
                        Text("Ninguna app está usando audio todavía. Reproduce algo en Safari, Chrome, Spotify…")
                            .font(.system(size: 12)).foregroundStyle(Theme.dim)
                    }
                    ForEach(catalog.apps) { app in
                        AppRow(app: app,
                               on: model.systemWide || model.selectedApps.contains(app.key),
                               locked: model.systemWide) { on in
                            if on { model.selectedApps.insert(app.key) } else { model.selectedApps.remove(app.key) }
                        }
                    }
                }
            }
            .frame(maxHeight: 330)

            Divider().overlay(Theme.border)
            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Salida")
                Picker("", selection: $model.outputUID) {
                    Text("Predeterminada del sistema").tag("")
                    ForEach(catalog.outputs) { Text($0.name).tag($0.uid) }
                }
                .labelsHidden()
                .help("Dispositivo de salida")
            }

            StatusBox()
        }
        .panel()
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
                    .foregroundStyle(on && app.isPlaying ? Theme.green : Theme.dim)
            }
            Spacer(minLength: 4)
            SwitchToggle(isOn: Binding(get: { on }, set: set))
                .disabled(locked)
                .help(locked ? "Desactiva «Todo el sistema» para elegir apps" : "Activar/desactivar EQ en esta app")
        }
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

    var body: some View {
        let bands = model.viewBands
        let sel = model.selectedIndex
        let r = model.range
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(bands.enumerated()), id: \.offset) { i, b in
                    VStack(spacing: 6) {
                        Button { model.selected = i } label: {
                            Text("\(i + 1)").font(.system(size: 12, weight: .bold))
                                .frame(width: 26, height: 26)
                                .background(Theme.band(i), in: Circle())
                                .foregroundStyle(Color(hex: 0x0B0D10))
                        }
                        .buttonStyle(.plain)
                        .help("Seleccionar banda")
                        Text(b.type.hasGain ? formatDB(b.gain) : "—").font(Theme.mono)
                        VFader(value: Binding(get: { clamp(b.gain, -r, r) }, set: { model.setGain(i, $0) }),
                               range: -r...r, color: Theme.band(i), enabled: b.type.hasGain)
                            .frame(height: 130)
                            .help("Ganancia de la banda · doble clic = 0 dB")
                        Text(formatFrequency(b.freq)).font(.system(size: 11, design: .monospaced)).foregroundStyle(Color(hex: 0xC9D0DB))
                        Text(b.type.short).font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.dim)
                    }
                    .frame(width: 66)
                    .padding(.vertical, 10)
                    .background(i == sel ? Color(hex: 0x1A1F27) : Theme.field, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(i == sel ? Theme.band(i) : Color(hex: 0x232831)))
                    .opacity(b.enabled ? 1 : 0.5)
                    .onTapGesture { model.selected = i }
                }
                if !model.isGraphic && model.settings.bands.count < maxBands {
                    Button { model.addBand() } label: {
                        Image(systemName: "plus").font(.system(size: 18))
                            .frame(width: 52, height: 220)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(style: StrokeStyle(lineWidth: 1, dash: [4])).foregroundStyle(Color(hex: 0x3A414D)))
                            .foregroundStyle(Theme.muted)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Añadir banda")
                }
            }
            .padding(12)
        }
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
    }
}

// MARK: - Banda seleccionada

struct BandDetail: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        let i = model.selectedIndex
        let b = model.selectedBand
        let color = Theme.band(i)
        let isG = model.isGraphic
        let r = model.range

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Circle().fill(color).frame(width: 14, height: 14)
                Text("Banda \(i + 1) · \(isG ? "Gráfico ISO \(formatFrequency(b.freq))" : b.type.label)")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                if !isG {
                    Button(b.enabled ? "Activa" : "Apagada") { model.updateBand(i) { $0.enabled.toggle() } }
                        .buttonStyle(ChipStyle(selected: b.enabled))
                        .help("Encender/apagar banda")
                    Button("Eliminar") { model.removeSelectedBand() }
                        .buttonStyle(ChipStyle())
                        .disabled(model.settings.bands.count <= 1)
                        .help("Quitar banda")
                }
            }

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel("Tipo de filtro")
                    Picker("", selection: Binding(get: { b.type }, set: { t in model.updateBand(i) { $0.type = t } })) {
                        ForEach(FilterType.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .disabled(isG)
                    .help("Forma del filtro")
                }
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel("Ancho de banda")
                    Text(String(format: "%.2f oct · Q %.2f", Biquad.octaves(forQ: b.q), b.q))
                        .font(.system(size: 13, design: .monospaced)).foregroundStyle(Color(hex: 0xC9D0DB))
                        .frame(height: 22)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Frecuencia
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionLabel("Frecuencia · 20 Hz – 20 kHz")
                    Spacer()
                    NumberField(value: b.freq, digits: 0, unit: "Hz", disabled: isG, help: "Escribe la frecuencia") { v in
                        if (20...20000).contains(v) { model.updateBand(i) { $0.freq = v } }
                    }
                }
                Slider(value: Binding(get: { log10(b.freq / 20) / 3 },
                                      set: { p in
                                          var f = 20 * pow(1000, p)
                                          f = f < 1000 ? f.rounded() : (f / 10).rounded() * 10
                                          model.updateBand(i) { $0.freq = f }
                                      }), in: 0...1)
                    .tint(color).disabled(isG)
                    .help("Frecuencia (escala logarítmica)")
                HStack(spacing: 4) {
                    ForEach([31.0, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000], id: \.self) { f in
                        Button(f >= 1000 ? "\(Int(f / 1000))k" : "\(Int(f))") { model.updateBand(i) { $0.freq = f } }
                            .buttonStyle(ChipStyle(selected: Int(b.freq.rounded()) == Int(f), compact: true))
                            .disabled(isG)
                            .help("Ir a esta frecuencia")
                    }
                }
            }

            // Ganancia
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionLabel("Ganancia · ±\(Int(r)) dB")
                    Spacer()
                    NumberField(value: b.gain, digits: 1, unit: "dB", disabled: !b.type.hasGain, help: "Escribe la ganancia") { v in
                        if (-r...r).contains(v) { model.updateBand(i) { $0.gain = v } }
                    }
                }
                Slider(value: Binding(get: { clamp(b.gain, -r, r) }, set: { model.setGain(i, $0) }), in: -r...r)
                    .tint(color).disabled(!b.type.hasGain)
                    .help("Ganancia de la banda")
            }

            // Q
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionLabel(isG ? "Factor Q global · 0.1 – 18" : "Factor Q · 0.1 – 18")
                    Spacer()
                    NumberField(value: b.q, digits: 2, unit: "Q", disabled: false, help: "Escribe el factor Q") { v in
                        if (0.1...18).contains(v) { model.updateBand(i) { $0.q = v } }
                    }
                }
                Slider(value: Binding(get: { log(b.q / 0.1) / log(180) },
                                      set: { p in model.updateBand(i) { $0.q = (0.1 * pow(180, p) * 100).rounded() / 100 } }),
                       in: 0...1)
                    .tint(color)
                    .help("Ancho de la curva: bajo = ancho, alto = estrecho")
                HStack(spacing: 4) {
                    Text("Ancho ← Q → Estrecho").font(.system(size: 11)).foregroundStyle(Theme.dim)
                    ForEach([0.5, 0.71, 1, 1.41, 2, 4, 8], id: \.self) { q in
                        Button(q == q.rounded() ? "\(Int(q))" : String(q)) { model.updateBand(i) { $0.q = q } }
                            .buttonStyle(ChipStyle(selected: abs(b.q - q) < 0.005, compact: true))
                            .help("Usar este Q")
                    }
                }
            }
        }
        .panel()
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

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Tono").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("Restablecer") { model.settings.bass = 0; model.settings.mid = 0; model.settings.treble = 0 }
                    .buttonStyle(ChipStyle())
                    .help("Poner tono en 0 dB")
            }
            HStack(alignment: .top) {
                knob("Graves", "Shelf · 100 Hz", $model.settings.bass, Theme.band(0), "Graves: realza o atenúa bajo 100 Hz")
                knob("Medios", "Campana · 1 kHz", $model.settings.mid, Theme.band(1), "Medios: realza o atenúa alrededor de 1 kHz")
                knob("Agudos", "Shelf · 10 kHz", $model.settings.treble, Theme.band(4), "Agudos: realza o atenúa sobre 10 kHz")
            }
            Text("Macros rápidos que se suman a las bandas. La curva naranja ya los incluye. Arrastra hacia arriba/abajo; doble clic = 0.")
                .font(.system(size: 12)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .panel()
    }

    private func knob(_ label: String, _ sub: String, _ v: Binding<Double>, _ c: Color, _ help: String) -> some View {
        VStack(spacing: 4) {
            Knob(value: v, color: c).help(help)
            Text(label).font(.system(size: 13, weight: .semibold))
            Text(formatDB(v.wrappedValue) + " dB").font(Theme.mono).foregroundStyle(c)
            Text(sub).font(.system(size: 11)).foregroundStyle(Theme.dim)
        }
        .frame(maxWidth: .infinity)
    }
}
