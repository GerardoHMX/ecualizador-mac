import SwiftUI

/// Estilo de la gráfica. En todos se ve la curva y los puntos se arrastran igual.
enum GraphStyle: String, CaseIterable, Identifiable {
    case clasica, barras, neon
    var id: String { rawValue }
    var label: String {
        switch self {
        case .clasica: "Clásica"
        case .barras: "Barras RGB"
        case .neon: "Neón"
        }
    }
    var icon: String {
        switch self {
        case .clasica: "chart.xyaxis.line"
        case .barras: "chart.bar.fill"
        case .neon: "sparkles"
        }
    }
    static let storageKey = "grafica.estilo"
}

/// Colores del estilo neón (fijos: siempre sobre fondo muy oscuro, también con el tema claro).
enum Neon {
    static let background = Color(hex: 0x07050F)
    static let cyan = Color(hex: 0x00F0FF)
    static let magenta = Color(hex: 0xFF2BD6)
    static let violet = Color(hex: 0x8A5CFF)
    static let blue = Color(hex: 0x2F8BFF)
    /// Degradado de izquierda a derecha (graves → agudos): rosa, violeta, azul.
    static let sweep = Gradient(colors: [magenta, violet, blue])
    static let gridMinor = Color(hex: 0x1C0F3A)
    static let gridMajor = Color(hex: 0x33186A)
    static let gridZero = Color(hex: 0x7B3FE4)
    static let label = Color(hex: 0xA08FD6)
    static let text = Color(hex: 0xF2ECFF)
}

/// Gráfica de 20 Hz – 20 kHz: rejilla, analizador, curva y puntos arrastrables.
struct GraphView: View {
    @Environment(EQModel.self) private var model
    @Environment(MeterModel.self) private var meters
    @Environment(\.surfaceOpacity) private var surfaceOpacity
    @AppStorage(GraphStyle.storageKey) private var styleRaw = GraphStyle.clasica.rawValue
    @State private var dragIndex: Int?

    private var style: GraphStyle { GraphStyle(rawValue: styleRaw) ?? .clasica }

    private struct Geo {
        let plot: CGRect
        let range: Double
        func x(_ f: Double) -> CGFloat { plot.minX + plot.width * CGFloat(log10(f / 20) / 3) }
        func y(_ db: Double) -> CGFloat {
            let v = plot.minY + plot.height * CGFloat(1 - (db + range) / (2 * range))
            return min(max(v, plot.minY - 6), plot.maxY + 6)
        }
        func ySpec(_ s: Float) -> CGFloat { plot.minY + plot.height * CGFloat(min(max(-s / 90, 0), 1)) }
        func freq(_ x: CGFloat) -> Double { clamp(20 * pow(1000, Double((x - plot.minX) / plot.width)), 20, 20000) }
        func gain(_ y: CGFloat) -> Double { clamp(range - Double((y - plot.minY) / plot.height) * 2 * range, -range, range) }
    }

    var body: some View {
        // Leer aquí para que la observación registre dependencias.
        let curve = model.curve()
        let bands = model.viewBands
        let sel = model.selectedIndex
        let selCurve = model.bandCurve(bands[sel])
        let range = model.range
        let bypass = model.bypass
        let pre = meters.pre, post = meters.post, hold = meters.hold
        let showPre = model.showPre, showPost = model.showPost, showHold = model.holdPeaks
        let style = self.style

        GeometryReader { proxy in
            let geo = Geo(plot: CGRect(x: 44, y: 14, width: proxy.size.width - 56, height: proxy.size.height - 40), range: range)
            Canvas { ctx, _ in
                switch style {
                case .clasica:
                    drawGrid(ctx, geo)
                    if showPre { drawSpectrum(ctx, geo, pre, fill: Color(hex: 0x788291, alpha: 0.16), stroke: Color(hex: 0x96A0AF, alpha: 0.45)) }
                    if showPost {
                        drawSpectrum(ctx, geo, post,
                                     fill: nil, gradient: Gradient(colors: [Theme.blue.opacity(0.42), Theme.blue.opacity(0.03)]),
                                     stroke: Theme.blue)
                        if showHold { drawLine(ctx, geo, hold, color: Theme.holdLine.opacity(0.7), dash: [2, 3]) }
                    }
                    drawCurves(ctx, geo, curve: curve, selCurve: selCurve, selColor: Theme.band(sel), bypass: bypass)
                case .barras:
                    drawGrid(ctx, geo)
                    if showPre || showPost {
                        drawBars(ctx, geo, showPost ? post : pre, hold: showHold ? hold : nil)
                    }
                    drawCurves(ctx, geo, curve: curve, selCurve: selCurve, selColor: Theme.band(sel), bypass: bypass)
                case .neon:
                    drawGrid(ctx, geo, neon: true)
                    if showPre || showPost {
                        drawNeonDots(ctx, geo, showPost ? post : pre, hold: showHold ? hold : nil)
                    }
                    drawNeonCurves(ctx, geo, curve: curve, selCurve: selCurve, selColor: Theme.band(sel), bypass: bypass)
                }
                drawNodes(ctx, geo, bands: bands, sel: sel, glow: style == .neon)
                drawTip(ctx, geo, band: bands[sel], color: Theme.band(sel), neon: style == .neon)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in drag(v, geo: geo, bands: bands) }
                    .onEnded { _ in
                        dragIndex = nil
                        model.sortAdvancedBands()
                    }
            )
            .simultaneousGesture(
                SpatialTapGesture(count: 2).onEnded { v in
                    if let i = nearestNode(v.location, geo: geo, bands: bands) {
                        model.selected = i
                        model.setGain(i, 0)
                    } else if model.canAddBand, geo.plot.contains(v.location) {
                        model.addBand(freq: geo.freq(v.location.x), gain: (geo.gain(v.location.y) * 10).rounded() / 10)
                    }
                }
            )
        }
        .background(style == .neon ? Neon.background : Theme.graphBG.opacity(surfaceOpacity), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(style == .neon ? Neon.gridMajor : Theme.border))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .help(model.isAdvanced
              ? "Arrastra un punto para mover su frecuencia y ganancia · Doble clic en un punto: 0 dB · Doble clic en un espacio vacío: nueva banda"
              : "Arrastra un punto hacia arriba o abajo para cambiar su ganancia · Doble clic en un punto: 0 dB")
        .accessibilityElement()
        .accessibilityLabel("Curva de ecualización de 20 Hz a 20 kHz con analizador de espectro")
    }

    // MARK: - Interacción

    private func nearestNode(_ p: CGPoint, geo: Geo, bands: [Band]) -> Int? {
        var best: (Int, CGFloat)?
        for (i, b) in bands.enumerated() {
            let c = CGPoint(x: geo.x(b.freq), y: b.type.hasGain ? geo.y(b.gain) : geo.y(0))
            let d = hypot(c.x - p.x, c.y - p.y)
            if d < 18, d < (best?.1 ?? .infinity) { best = (i, d) }
        }
        return best?.0
    }

    private func drag(_ v: DragGesture.Value, geo: Geo, bands: [Band]) {
        if dragIndex == nil {
            guard let i = nearestNode(v.startLocation, geo: geo, bands: bands) else { return }
            dragIndex = i
            model.selected = i
        }
        guard let i = dragIndex, bands.indices.contains(i) else { return }
        if model.isAdvanced {
            // Modo avanzado: frecuencia (horizontal) y ganancia (vertical); los cortes sólo se mueven en frecuencia.
            let f = geo.freq(v.location.x)
            let g = (geo.gain(v.location.y) * 10).rounded() / 10
            model.updateBand(i) { b in
                b.freq = f >= 1000 ? (f / 10).rounded() * 10 : f.rounded()
                if b.type.hasGain { b.gain = g }
            }
        } else {
            model.setGain(i, geo.gain(v.location.y))
        }
    }

    // MARK: - Dibujo

    private func drawGrid(_ ctx: GraphicsContext, _ geo: Geo, neon: Bool = false) {
        let label = neon ? Neon.label : Theme.dim
        let p = geo.plot
        var minor = Path(), major = Path()
        for m in [1.0, 10, 100, 1000] {
            for d in 2...9 {
                let f = Double(d) * m * 10
                guard f <= 20000 else { continue }
                let x = geo.x(f)
                let isMajor = [20.0, 100, 200, 1000, 2000, 10000, 20000].contains(f)
                (isMajor ? { major.move(to: CGPoint(x: x, y: p.minY)); major.addLine(to: CGPoint(x: x, y: p.maxY)) }
                         : { minor.move(to: CGPoint(x: x, y: p.minY)); minor.addLine(to: CGPoint(x: x, y: p.maxY)) })()
            }
        }
        major.move(to: CGPoint(x: geo.x(20), y: p.minY)); major.addLine(to: CGPoint(x: geo.x(20), y: p.maxY))
        major.move(to: CGPoint(x: geo.x(20000), y: p.minY)); major.addLine(to: CGPoint(x: geo.x(20000), y: p.maxY))

        let step: Double = [6: 2, 12: 3, 15: 5, 18: 6][Int(geo.range)].map(Double.init) ?? 5
        var d = -geo.range
        var zero = Path()
        while d <= geo.range + 0.001 {
            let y = geo.y(d)
            if abs(d) < 0.001 { zero.move(to: CGPoint(x: p.minX, y: y)); zero.addLine(to: CGPoint(x: p.maxX, y: y)) }
            else { minor.move(to: CGPoint(x: p.minX, y: y)); minor.addLine(to: CGPoint(x: p.maxX, y: y)) }
            let label = d > 0 ? "+\(Int(d))" : "\(Int(d))"
            ctx.draw(Text(label).font(.system(size: 10, design: .monospaced)).foregroundColor(neon ? Neon.label : Theme.dim),
                     at: CGPoint(x: p.minX - 6, y: y), anchor: .trailing)
            d += step
        }
        ctx.stroke(minor, with: .color(neon ? Neon.gridMinor : Theme.gridMinor), lineWidth: 1)
        ctx.stroke(major, with: .color(neon ? Neon.gridMajor : Theme.gridMajor), lineWidth: 1)
        if neon {
            var glow = ctx
            glow.addFilter(.shadow(color: Neon.gridZero, radius: 4))
            glow.stroke(zero, with: .color(Neon.gridZero), lineWidth: 1)
        } else {
            ctx.stroke(zero, with: .color(Theme.gridZero), lineWidth: 1)
        }

        let labels: [(Double, String)] = [(20, "20"), (50, "50"), (100, "100"), (200, "200"), (500, "500"),
                                          (1000, "1k"), (2000, "2k"), (5000, "5k"), (10000, "10k"), (20000, "20k")]
        for (i, (f, t)) in labels.enumerated() {
            let anchor: UnitPoint = i == 0 ? .topLeading : (i == labels.count - 1 ? .topTrailing : .top)
            ctx.draw(Text(t).font(.system(size: 10, design: .monospaced)).foregroundColor(label),
                     at: CGPoint(x: geo.x(f), y: p.maxY + 8), anchor: anchor)
        }
    }

    private func spectrumPath(_ geo: Geo, _ data: [Float], closed: Bool) -> Path {
        var path = Path()
        let freqs = EQModel.curveFrequencies
        guard data.count == freqs.count else { return path }
        if closed { path.move(to: CGPoint(x: geo.x(freqs[0]), y: geo.plot.maxY)) }
        for (i, f) in freqs.enumerated() {
            let pt = CGPoint(x: geo.x(f), y: geo.ySpec(data[i]))
            if i == 0 && !closed { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        if closed {
            path.addLine(to: CGPoint(x: geo.x(freqs.last!), y: geo.plot.maxY))
            path.closeSubpath()
        }
        return path
    }

    private func drawSpectrum(_ ctx: GraphicsContext, _ geo: Geo, _ data: [Float], fill: Color?, gradient: Gradient? = nil, stroke: Color) {
        let area = spectrumPath(geo, data, closed: true)
        if let gradient {
            ctx.fill(area, with: .linearGradient(gradient, startPoint: CGPoint(x: 0, y: geo.plot.minY), endPoint: CGPoint(x: 0, y: geo.plot.maxY)))
        } else if let fill {
            ctx.fill(area, with: .color(fill))
        }
        ctx.stroke(spectrumPath(geo, data, closed: false), with: .color(stroke), lineWidth: 1.2)
    }

    private func drawLine(_ ctx: GraphicsContext, _ geo: Geo, _ data: [Float], color: Color, dash: [CGFloat]) {
        ctx.stroke(spectrumPath(geo, data, closed: false), with: .color(color), style: StrokeStyle(lineWidth: 1, dash: dash))
    }

    private func curvePath(_ geo: Geo, _ c: [Double]) -> Path {
        var path = Path()
        for (i, f) in EQModel.curveFrequencies.enumerated() {
            let pt = CGPoint(x: geo.x(f), y: geo.y(c[i]))
            i == 0 ? path.move(to: pt) : path.addLine(to: pt)
        }
        return path
    }

    private func closedToZero(_ geo: Geo, _ path: Path) -> Path {
        var p = path
        p.addLine(to: CGPoint(x: geo.x(20000), y: geo.y(0)))
        p.addLine(to: CGPoint(x: geo.x(20), y: geo.y(0)))
        p.closeSubpath()
        return p
    }

    private func drawCurves(_ ctx: GraphicsContext, _ geo: Geo, curve: [Double], selCurve: [Double], selColor: Color, bypass: Bool) {
        let sel = curvePath(geo, selCurve)
        ctx.fill(closedToZero(geo, sel), with: .color(selColor.opacity(0.16)))
        ctx.stroke(sel, with: .color(selColor.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        let main = curvePath(geo, curve)
        let color = bypass ? Theme.dim : Theme.accent
        ctx.fill(closedToZero(geo, main), with: .color(color.opacity(0.10)))
        ctx.stroke(main, with: .color(color), style: StrokeStyle(lineWidth: 2.5, lineJoin: .round, dash: bypass ? [6, 4] : []))
    }

    private func drawNodes(_ ctx: GraphicsContext, _ geo: Geo, bands: [Band], sel: Int, glow: Bool = false) {
        for (i, b) in bands.enumerated() {
            let c = CGPoint(x: geo.x(b.freq), y: b.type.hasGain ? geo.y(b.gain) : geo.y(0))
            let r: CGFloat = i == sel ? 12 : 9.5
            let rect = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)
            var node = ctx
            node.opacity = b.enabled ? 1 : 0.35
            if glow {
                var halo = node
                halo.addFilter(.shadow(color: Theme.band(i), radius: 8))
                halo.fill(Circle().path(in: rect), with: .color(Theme.band(i)))
            }
            node.fill(Circle().path(in: rect), with: .color(Theme.band(i)))
            node.stroke(Circle().path(in: rect), with: .color(i == sel ? Theme.text : Theme.graphBG), lineWidth: i == sel ? 3 : 2)
            node.draw(Text("\(i + 1)").font(.system(size: 10, weight: .bold)).foregroundColor(Theme.onColor), at: c)
        }
    }

    private func drawTip(_ ctx: GraphicsContext, _ geo: Geo, band b: Band, color: Color, neon: Bool = false) {
        let nx = geo.x(b.freq), ny = b.type.hasGain ? geo.y(b.gain) : geo.y(0)
        var text = formatFrequency(b.freq)
        if b.type.hasGain { text += "  \(formatDB(b.gain)) dB" }
        text += "  Q \(String(format: "%.2f", b.q))"
        let w: CGFloat = 210, h: CGFloat = 24
        let x = clamp(nx - w / 2, geo.plot.minX + 4, geo.plot.maxX - w - 4)
        let y = ny - 44 < geo.plot.minY ? ny + 20 : ny - 44
        let rect = CGRect(x: x, y: y, width: w, height: h)
        ctx.fill(RoundedRectangle(cornerRadius: 6).path(in: rect), with: .color(neon ? Color(hex: 0x120A24) : Theme.selectedBG))
        ctx.stroke(RoundedRectangle(cornerRadius: 6).path(in: rect), with: .color(color), lineWidth: 1)
        ctx.draw(Text(text).font(.system(size: 11, design: .monospaced)).foregroundColor(neon ? Neon.text : Theme.text),
                 at: CGPoint(x: rect.midX, y: rect.midY))
    }

    // MARK: - Barras RGB

    /// Espectro como barras de LED segmentadas: color de arcoíris de graves (rojo) a agudos (violeta)
    /// y una marca de pico encima de cada barra.
    private func drawBars(_ ctx: GraphicsContext, _ geo: Geo, _ data: [Float], hold: [Float]?) {
        let freqs = EQModel.curveFrequencies
        guard data.count == freqs.count else { return }
        let p = geo.plot
        let n = max(24, min(72, Int(p.width / 14)))
        let segment: CGFloat = 5, segmentGap: CGFloat = 2, barGap: CGFloat = 3
        var j = 0
        for i in 0..<n {
            let f0 = 20 * pow(1000, Double(i) / Double(n)), f1 = 20 * pow(1000, Double(i + 1) / Double(n))
            // Lo más fuerte de esta franja de frecuencias (y su pico retenido)
            var v: Float = -120, h: Float = -120
            while j < freqs.count && freqs[j] < f1 {
                if freqs[j] >= f0 { v = max(v, data[j]); if let hold { h = max(h, hold[j]) } }
                j += 1
            }
            if v <= -120 { let k = min(freqs.count - 1, max(0, j - 1)); v = data[k]; if let hold { h = hold[k] } }
            let x0 = geo.x(f0) + barGap / 2, w = max(1, geo.x(f1) - geo.x(f0) - barGap)
            let top = geo.ySpec(v)
            let color = Color(hue: Double(i) / Double(n - 1) * 0.83, saturation: 0.88, brightness: 1)
            var bar = Path()
            var y = p.maxY - segment
            while y >= top - segment / 2 && y >= p.minY {
                bar.addRoundedRect(in: CGRect(x: x0, y: y, width: w, height: segment), cornerSize: CGSize(width: 1.5, height: 1.5))
                y -= segment + segmentGap
            }
            ctx.fill(bar, with: .linearGradient(Gradient(colors: [color, color.opacity(0.55)]),
                                                startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: p.maxY)))
            if hold != nil, h > -110 {
                let hy = max(p.minY, geo.ySpec(h) - 4)
                ctx.fill(Path(roundedRect: CGRect(x: x0, y: hy, width: w, height: 2.5), cornerRadius: 1), with: .color(color))
            }
        }
    }

    // MARK: - Neón

    /// Espectro como forma de onda de puntos: columnas de cuadritos espejadas desde la línea de 0 dB
    /// (el centro), más chicos hacia las puntas, con degradado rosa → violeta → azul.
    private func drawNeonDots(_ ctx: GraphicsContext, _ geo: Geo, _ data: [Float], hold: [Float]?) {
        let freqs = EQModel.curveFrequencies
        guard data.count == freqs.count else { return }
        let p = geo.plot
        let mid = geo.y(0)
        let half = min(mid - p.minY, p.maxY - mid) * 0.94
        let step: CGFloat = 7, dot: CGFloat = 4.2
        let shade = GraphicsContext.Shading.linearGradient(Neon.sweep, startPoint: CGPoint(x: p.minX, y: 0), endPoint: CGPoint(x: p.maxX, y: 0))
        var dots = Path(), peaks = Path()
        var j = 0
        var x = p.minX + step / 2
        while x < p.maxX {
            // Lo más fuerte del espectro bajo esta columna
            let f0 = geo.freq(x - step / 2), f1 = geo.freq(x + step / 2)
            var v: Float = -120, h: Float = -120
            while j < freqs.count && freqs[j] < f1 {
                if freqs[j] >= f0 { v = max(v, data[j]); if let hold { h = max(h, hold[j]) } }
                j += 1
            }
            if v <= -120 { let k = min(freqs.count - 1, max(0, j - 1)); v = data[k]; if let hold { h = hold[k] } }
            let amp = CGFloat(clamp((Double(v) + 80) / 70, 0, 1)) * half
            var d: CGFloat = 0
            while d <= amp {
                let s = dot * (1 - 0.55 * (d / max(half, 1)))      // más chicos hacia las puntas
                dots.addRect(CGRect(x: x - s / 2, y: mid - d - s / 2, width: s, height: s))
                if d > 0 { dots.addRect(CGRect(x: x - s / 2, y: mid + d - s / 2, width: s, height: s)) }
                d += step
            }
            if hold != nil {
                let ha = CGFloat(clamp((Double(h) + 80) / 70, 0, 1)) * half
                if ha > amp + step / 2 {
                    peaks.addRect(CGRect(x: x - 1.6, y: mid - ha - 1.6, width: 3.2, height: 3.2))
                    peaks.addRect(CGRect(x: x - 1.6, y: mid + ha - 1.6, width: 3.2, height: 3.2))
                }
            }
            x += step
        }
        var glow = ctx
        glow.addFilter(.shadow(color: Neon.violet.opacity(0.9), radius: 6))
        glow.opacity = 0.9
        glow.fill(dots, with: shade)
        ctx.fill(peaks, with: shade)
    }

    /// Curva con degradado y brillo, más réplicas tenues que convergen hacia 0 dB (haz de líneas).
    /// La curva principal es la exacta: los puntos se leen sobre ella.
    private func drawNeonCurves(_ ctx: GraphicsContext, _ geo: Geo, curve: [Double], selCurve: [Double], selColor: Color, bypass: Bool) {
        let p = geo.plot
        let sel = curvePath(geo, selCurve)
        ctx.stroke(sel, with: .color(selColor.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        let shade = GraphicsContext.Shading.linearGradient(bypass ? Gradient(colors: [Neon.label, Neon.label]) : Neon.sweep,
                                                           startPoint: CGPoint(x: p.minX, y: 0), endPoint: CGPoint(x: p.maxX, y: 0))
        for k in [0.2, 0.4, 0.6, 0.8] {
            ctx.stroke(curvePath(geo, curve.map { $0 * k }), with: shade,
                       style: StrokeStyle(lineWidth: 1, lineJoin: .round, dash: bypass ? [6, 4] : []))
        }
        let main = curvePath(geo, curve)
        var glow = ctx
        glow.addFilter(.shadow(color: bypass ? Neon.label : Neon.violet, radius: 10))
        glow.stroke(main, with: shade, style: StrokeStyle(lineWidth: 3, lineJoin: .round, dash: bypass ? [6, 4] : []))
        ctx.stroke(main, with: .color(.white.opacity(0.7)), style: StrokeStyle(lineWidth: 1, lineJoin: .round, dash: bypass ? [6, 4] : []))
    }
}
