import SwiftUI

struct ContentView: View {
    @Environment(EQModel.self) private var model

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
        .background(Theme.window)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
        .frame(minWidth: 760, minHeight: 600)
    }

    /// Distribución según el ancho disponible: 3 columnas, 2 columnas o una sola.
    @ViewBuilder
    private func layout(width w: CGFloat) -> some View {
        if w >= 1310 {
            HStack(alignment: .top, spacing: 16) {
                SourcesPanel().frame(width: 270)
                MainColumn(width: w - 270 - 300 - 32)
                LevelPanel().frame(width: 300)
            }
        } else if w >= 880 {
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 16) {
                    SourcesPanel()
                    LevelPanel()
                }
                .frame(width: 290)
                MainColumn(width: w - 290 - 16)
            }
        } else {
            VStack(spacing: 16) {
                MainColumn(width: w)
                HStack(alignment: .top, spacing: 16) {
                    SourcesPanel()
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
    @State private var confirmReset = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { title; Spacer(minLength: 8); VolumeControl(); ab; reset; bypass; power }
            VStack(spacing: 8) {
                HStack(spacing: 14) { title; Spacer(minLength: 8); bypass; power }
                HStack(spacing: 14) { VolumeControl(); Spacer(minLength: 8); ab; reset }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color(hex: 0x101318))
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
            Button("A") { model.switchAB(to: .a) }.buttonStyle(ChipStyle(selected: model.ab == .a)).help("Ajuste A (comparar)")
            Button("B") { model.switchAB(to: .b) }.buttonStyle(ChipStyle(selected: model.ab == .b)).help("Ajuste B (comparar)")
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
            Text("El ecualizador, los efectos de sonido, el audio espacial, las mejoras, el volumen y el objetivo de nivel vuelven a sus valores de fábrica. Se conservan «Igualar sonoridad», el limitador, las apps interceptadas y la salida de audio.")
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

    private var subtitle: String {
        let what = model.systemWide ? "todo el sistema" : "\(model.selectedApps.count) apps"
        return controller.isRunning ? "Interceptando \(what) → \(controller.outputName)" : "Sin interceptar"
    }
}

/// Volumen general de la fuente interceptada, con silencio.
private struct VolumeControl: View {
    @Environment(EQModel.self) private var model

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
            Slider(value: Binding(get: { model.volume }, set: { model.volume = $0; if model.muted { model.muted = false } }), in: 0...1)
                .controlSize(.small)
                .tint(Theme.accent)
                .frame(width: 120)
                .help("Volumen general de la fuente")
            Text(model.muted ? "Mudo" : "\(Int((v * 100).rounded())) %")
                .font(Theme.mono).foregroundStyle(Color(hex: 0xC9D0DB))
                .frame(width: 44, alignment: .trailing)
        }
    }
}

private struct Toolbar: View {
    @Environment(EQModel.self) private var model

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { range; Spacer(minLength: 16); analyzer }
            VStack(alignment: .leading, spacing: 8) { range; analyzer }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) { keys; Spacer(minLength: 18); hint }
            VStack(alignment: .leading, spacing: 6) { keys; hint }
        }
        .font(.system(size: 12))
        .foregroundStyle(Theme.muted)
    }

    private var hint: some View {
        Text("10 bandas ISO · Arrastra un punto hacia arriba o abajo · Doble clic en un punto: 0 dB")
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
