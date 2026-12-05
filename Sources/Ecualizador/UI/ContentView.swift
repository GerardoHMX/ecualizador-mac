import SwiftUI

struct ContentView: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar()
            Divider().overlay(Theme.border)
            ScrollView {
                HStack(alignment: .top, spacing: 16) {
                    SourcesPanel().frame(width: 250)
                    VStack(spacing: 12) {
                        Toolbar()
                        GraphView().frame(height: 330)
                        Legend()
                        BandStrip()
                        HStack(alignment: .top, spacing: 12) {
                            BandDetail()
                            ToneView().frame(width: 300)
                        }
                    }
                    .frame(minWidth: 640)
                    LevelPanel().frame(width: 300)
                }
                .padding(16)
            }
        }
        .background(Theme.window)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
        .frame(minWidth: 1280, minHeight: 820)
    }
}

private struct HeaderBar: View {
    @Environment(EQModel.self) private var model
    @Environment(AudioController.self) private var controller

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 14) {
            Image(systemName: "slider.vertical.3").font(.system(size: 18)).foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text("Ecualizador").font(.system(size: 15, weight: .bold))
                Text(subtitle).font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            Spacer()
            HStack(spacing: 8) {
                Text("Preset").font(.system(size: 12)).foregroundStyle(Theme.muted)
                Picker("", selection: Binding(get: { model.settings.presetID }, set: { model.applyPreset($0) })) {
                    ForEach(Presets.all) { Text($0.name).tag($0.id) }
                    if model.settings.presetID == "custom" { Text("Personalizado").tag("custom") }
                }
                .labelsHidden().frame(width: 210)
                .help("Cargar un ajuste predefinido")
            }
            HStack(spacing: 4) {
                Button("A") { model.switchAB(to: .a) }.buttonStyle(ChipStyle(selected: model.ab == .a)).help("Ajuste A (comparar)")
                Button("B") { model.switchAB(to: .b) }.buttonStyle(ChipStyle(selected: model.ab == .b)).help("Ajuste B (comparar)")
            }
            Button("Bypass") { model.bypass.toggle() }
                .buttonStyle(ChipStyle(selected: model.bypass))
                .help("Escuchar sin ecualizar")
            Button {
                model.engineEnabled.toggle()
            } label: {
                Label(model.engineEnabled ? "Encendido" : "Apagado", systemImage: "power")
            }
            .buttonStyle(ChipStyle(selected: model.engineEnabled))
            .help("Encender/apagar la captura de audio")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color(hex: 0x101318))
    }

    private var subtitle: String {
        let what = model.systemWide ? "todo el sistema" : "\(model.selectedApps.count) apps"
        return controller.isRunning ? "Interceptando \(what) → \(controller.outputName)" : "Sin interceptar"
    }
}

private struct Toolbar: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 16) {
            HStack(spacing: 4) {
                Button("Paramétrico") { model.setMode(.parametric) }
                    .buttonStyle(ChipStyle(selected: !model.isGraphic)).help("Bandas libres: tipo, frecuencia y Q")
                Button("Gráfico · 10 bandas") { model.setMode(.graphic) }
                    .buttonStyle(ChipStyle(selected: model.isGraphic)).help("10 bandas fijas ISO")
            }
            HStack(spacing: 4) {
                SectionLabel("Rango").padding(.trailing, 4)
                ForEach([6.0, 12, 15, 18], id: \.self) { r in
                    Button("±\(Int(r)) dB") { model.setRange(r) }
                        .buttonStyle(ChipStyle(selected: model.range == r))
                        .help("Escala máxima de ganancia")
                }
            }
            Spacer()
            HStack(spacing: 4) {
                SectionLabel("Analizador").padding(.trailing, 4)
                Button("Pre") { model.showPre.toggle() }.buttonStyle(ChipStyle(selected: model.showPre)).help("Espectro antes del EQ")
                Button("Post") { model.showPost.toggle() }.buttonStyle(ChipStyle(selected: model.showPost)).help("Espectro después del EQ")
                Button("Retener picos") { model.holdPeaks.toggle() }.buttonStyle(ChipStyle(selected: model.holdPeaks)).help("Marcar picos recientes")
            }
        }
    }
}

private struct Legend: View {
    var body: some View {
        HStack(spacing: 18) {
            HStack(spacing: 6) { RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 16, height: 3); Text("Curva de EQ") }
            HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(Theme.blue).frame(width: 12, height: 12); Text("Espectro post-EQ") }
            HStack(spacing: 6) { RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x5B6472)).frame(width: 12, height: 12); Text("Espectro pre-EQ") }
            Spacer()
            Text("Arrastra un punto: frecuencia + ganancia · Doble clic en la gráfica: nueva banda")
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.muted)
    }
}
