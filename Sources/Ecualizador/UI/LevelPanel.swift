import SwiftUI

struct LevelPanel: View {
    @Environment(EQModel.self) private var model
    @Environment(MeterModel.self) private var m
    @Environment(AudioController.self) private var controller
    @AppStorage(SectionKey.nivel.storageKey) private var collapsed = false

    var body: some View {
        let active = model.autoGain || model.limiter
        VStack(alignment: .leading, spacing: 14) {
            CollapsibleHeader(title: "Nivel y sonoridad", collapsed: $collapsed, active: active, summary: summary, tint: Theme.accent)
            if !collapsed { content }
        }
        .panel(highlight: collapsed && active ? Theme.accent : nil)
    }

    private var summary: String {
        var parts = ["Objetivo \(model.target.label)"]
        if model.autoGain { parts.append("igualando") }
        if model.limiter { parts.append("limitador") }
        if !model.autoGain && !model.limiter { parts.append("sin igualar ni limitar") }
        let st = m.shortTerm
        if st > -99 { parts.append(formatLevel(st) + " LUFS") }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var content: some View {
        @Bindable var model = model
        let t = model.target
        let big: Double = t.metric == .lufs ? m.shortTerm : (t.metric == .rms ? m.rms : m.truePeak)
        let delta = big - t.value
        let onTarget = abs(delta) < 1 && big > -99

        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(t.metric == .lufs ? "Sonoridad a corto plazo (3 s)" : (t.metric == .rms ? "Nivel RMS" : "Pico verdadero (true peak)"))
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(formatLevel(big)).font(.system(size: 38, weight: .semibold, design: .monospaced))
                    Text(t.unit).font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
                Text("Objetivo \(t.label) · " + (big > -99 ? (onTarget ? "en objetivo " : "") + formatDB(delta) + (t.metric == .lufs ? " LU" : " dB") : "sin señal"))
                    .font(.system(size: 12)).foregroundStyle(onTarget ? Theme.green : Theme.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border))

            SectionLabel("Objetivo")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(LevelTarget.all) { tg in
                    let on = tg.id == model.targetID
                    Button { model.targetID = tg.id } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tg.label).font(.system(size: 13, weight: .semibold, design: .monospaced))
                            Text(tg.desc).font(.system(size: 11)).foregroundStyle(Theme.muted)
                                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(.horizontal, 10).padding(.vertical, 8)
                        .background(on ? Color(hex: 0x2A2112) : Theme.field, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? Theme.accent : Theme.chipBorder))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Llevar la salida a \(tg.label)")
                }
            }

            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Igualar sonoridad").font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text("Ganancia automática \(formatDB(m.autoGainDB)) dB").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer()
                SwitchToggle(isOn: $model.autoGain).help("Ajusta el volumen al objetivo")
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionLabel("Preamp")
                    Spacer()
                    Text(formatDB(model.settings.preamp) + " dB").font(Theme.mono)
                }
                Slider(value: $model.settings.preamp, in: -15...15, step: 0.1)
                    .tint(Theme.accent)
                    .help("Ganancia antes del EQ: deja margen a los realces")
                let mb = model.maxBoost
                Button("Compensar picos (\(mb > 0.05 ? "−" + String(format: "%.1f", mb) + " dB" : "sin picos"))") { model.compensatePreamp() }
                    .buttonStyle(ChipStyle())
                    .help("Bajar preamp para evitar saturación")
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Limitador").font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text("Reducción \(String(format: "%.1f", m.limiterGR)) dB").font(.system(size: 11, design: .monospaced)).foregroundStyle(Theme.muted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .layoutPriority(-1)
                Spacer(minLength: 4)
                Picker("", selection: $model.ceiling) {
                    Text("−0.1 dBTP").tag(-0.1)
                    Text("−1 dBTP").tag(-1.0)
                    Text("−2 dBTP").tag(-2.0)
                }
                .labelsHidden().fixedSize()
                .help("Pico máximo permitido")
                SwitchToggle(isOn: $model.limiter).help("Evita picos sobre el techo")
            }

            Divider().overlay(Theme.border)

            VStack(spacing: 10) {
                LevelBar(label: "Pico L", value: m.peakL, color: levelColor(m.peakL), target: t.metric == .peak ? t.value : nil)
                LevelBar(label: "Pico R", value: m.peakR, color: levelColor(m.peakR), target: t.metric == .peak ? t.value : nil)
                LevelBar(label: "RMS", value: m.rms, color: Theme.blue, target: t.metric == .rms ? t.value : nil)
                LevelBar(label: "LUFS M", value: m.momentary, color: Theme.accent, target: t.metric == .lufs ? t.value : nil)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                readout("Momentáneo", m.momentary, "LUFS")
                readout("Corto plazo", m.shortTerm, "LUFS")
                readout("Integrado", m.integrated, "LUFS")
                readout("True peak", m.truePeak, "dBTP")
                readout("RMS", m.rms, "dBFS")
                readout("Auto-ganancia", m.autoGainDB, "dB", signed: true)
            }

            Button("Reiniciar integrado") { controller.resetIntegrated() }
                .buttonStyle(ChipStyle())
                .help("Reiniciar medición integrada")
        }
    }

    private func readout(_ label: String, _ v: Double, _ unit: String, signed: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 11)).foregroundStyle(Theme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(signed ? formatDB(v) : formatLevel(v)).font(.system(size: 15, weight: .semibold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.7)
                Text(unit).font(.system(size: 11)).foregroundStyle(Theme.dim)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.border))
    }
}
