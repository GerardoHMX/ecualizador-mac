import SwiftUI

/// Fader vertical con centro en 0 dB. Doble clic = 0.
struct VFader: View {
    @Binding var value: Double
    var range: ClosedRange<Double>
    var color: Color
    var enabled = true
    var step = 0.1

    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            let span = range.upperBound - range.lowerBound
            let yv = h * CGFloat(1 - (value - range.lowerBound) / span)
            let y0 = h * CGFloat(1 - (0 - range.lowerBound) / span)
            ZStack(alignment: .top) {
                Capsule().fill(Theme.track).frame(width: 6, height: h)
                Rectangle().fill(color.opacity(0.85))
                    .frame(width: 6, height: abs(yv - y0))
                    .offset(y: min(yv, y0))
                Rectangle().fill(Theme.dim).frame(width: 14, height: 1).offset(y: y0)
                RoundedRectangle(cornerRadius: 4).fill(.white).overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.chipBorder))
                    .frame(width: 24, height: 12)
                    .shadow(radius: 1)
                    .offset(y: yv - 6)
            }
            .frame(width: g.size.width, height: h, alignment: .top)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let f = 1 - Double(v.location.y / h)
                value = ((clamp(range.lowerBound + f * span, range.lowerBound, range.upperBound)) / step).rounded() * step
            })
            .onTapGesture(count: 2) { value = 0 }
        }
        .frame(width: 30)
        .opacity(enabled ? 1 : 0.35)
        .allowsHitTesting(enabled)
        .accessibilityElement()
        .accessibilityValue("\(formatDB(value)) dB")
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: value = min(range.upperBound, value + 0.5)
            case .decrement: value = max(range.lowerBound, value - 0.5)
            @unknown default: break
            }
        }
    }
}

/// Perilla rotatoria (arrastre vertical). Doble clic = 0.
struct Knob: View {
    @Binding var value: Double
    var range: Double = 12
    var color: Color
    @State private var start: Double?

    var body: some View {
        let a = value / range * 135
        ZStack {
            Circle().fill(Theme.well).overlay(Circle().stroke(Theme.chipBorder)).frame(width: 40, height: 40)
            ArcShape(from: -135, to: 135).stroke(Theme.track, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            ArcShape(from: min(0, a), to: max(0, a)).stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            Rectangle().fill(Theme.text).frame(width: 2.5, height: 14).offset(y: -9).rotationEffect(.degrees(a))
        }
        .frame(width: 64, height: 64)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 1)
            .onChanged { v in
                if start == nil { start = value }
                let nv = (start ?? 0) - Double(v.translation.height) / 6
                value = (clamp(nv, -range, range) * 2).rounded() / 2
            }
            .onEnded { _ in start = nil })
        .onTapGesture(count: 2) { value = 0 }
        .accessibilityElement()
        .accessibilityValue("\(formatDB(value)) dB")
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: value = min(range, value + 0.5)
            case .decrement: value = max(-range, value - 0.5)
            @unknown default: break
            }
        }
    }
}

struct ArcShape: Shape {
    var from: Double
    var to: Double
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addArc(center: CGPoint(x: rect.midX, y: rect.midY), radius: min(rect.width, rect.height) / 2 - 8,
                 startAngle: .degrees(from - 90), endAngle: .degrees(to - 90), clockwise: false)
        return p
    }
}

/// Barra horizontal de nivel con marcador de objetivo.
struct LevelBar: View {
    var label: String
    var value: Double
    var color: Color
    var target: Double?
    var floor: Double = -60

    var body: some View {
        HStack(spacing: 8) {
            Text(label).font(.system(size: 11)).foregroundStyle(Theme.muted).frame(width: 58, alignment: .leading)
            GeometryReader { g in
                let w = g.size.width
                let frac = CGFloat(clamp((value - floor) / -floor, 0, 1))
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 5).fill(Theme.well)
                    RoundedRectangle(cornerRadius: 5).fill(color).frame(width: w * frac)
                    if let target {
                        Rectangle().fill(Theme.text).frame(width: 2)
                            .offset(x: w * CGFloat(clamp((target - floor) / -floor, 0, 1)) - 1)
                    }
                }
            }
            .frame(height: 10)
            Text(formatLevel(value)).font(Theme.mono).frame(width: 50, alignment: .trailing)
        }
    }
}

func levelColor(_ v: Double) -> Color { v > -1 ? Theme.red : (v > -6 ? Theme.accent : Theme.blue) }
