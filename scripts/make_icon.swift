// Dibuja el ícono de la app (1024×1024) y lo guarda como PNG.
// Uso: swift scripts/make_icon.swift salida.png
import AppKit

func rgb(_ h: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((h >> 16) & 0xff) / 255, green: CGFloat((h >> 8) & 0xff) / 255,
            blue: CGFloat(h & 0xff) / 255, alpha: a)
}

let S: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// Placa con la forma estándar de macOS (824 px, margen 100) y sombra.
let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
let platePath = CGPath(roundedRect: plate, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0x000000, 0.45))
ctx.addPath(platePath); ctx.setFillColor(rgb(0x12151A)); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(platePath); ctx.clip()
let bg = CGGradient(colorsSpace: cs, colors: [rgb(0x222833), rgb(0x0C0E12)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])

// Cuadrícula tenue.
ctx.setStrokeColor(rgb(0xFFFFFF, 0.05)); ctx.setLineWidth(3)
for i in 1..<6 { let x = 100 + CGFloat(i) * 824 / 6; ctx.move(to: CGPoint(x: x, y: 100)); ctx.addLine(to: CGPoint(x: x, y: 924)) }
for i in 1..<4 { let y = 100 + CGFloat(i) * 824 / 4; ctx.move(to: CGPoint(x: 100, y: y)); ctx.addLine(to: CGPoint(x: 924, y: y)) }
ctx.strokePath()

// Barras de espectro al fondo.
let bars = 15
let colors: [UInt32] = [0xFF8A4C, 0xF5C542, 0x9BE15D, 0x3DD6B5, 0x4FB3FF, 0x8C8CFF, 0xD77BFF]
for i in 0..<bars {
    let t = CGFloat(i) / CGFloat(bars - 1)
    let h = 140 + 230 * (0.55 + 0.45 * sin(t * 5.2 + 0.6)) * (1 - 0.45 * t)
    let w: CGFloat = 824 / CGFloat(bars)
    let r = CGRect(x: 100 + CGFloat(i) * w + 7, y: 100, width: w - 14, height: h)
    ctx.setFillColor(rgb(colors[Int(t * CGFloat(colors.count - 1) + 0.5)], 0.16))
    ctx.addPath(CGPath(roundedRect: r, cornerWidth: 8, cornerHeight: 8, transform: nil)); ctx.fillPath()
}

// Curva de ecualización.
func curveY(_ x: CGFloat) -> CGFloat {
    let t = (x - 100) / 824
    return 512 + 165 * exp(-pow((t - 0.2) / 0.11, 2)) - 120 * exp(-pow((t - 0.52) / 0.1, 2)) + 150 * exp(-pow((t - 0.82) / 0.12, 2))
}
let curve = CGMutablePath()
for x in stride(from: CGFloat(60), through: 964, by: 4) {
    let p = CGPoint(x: x, y: curveY(x))
    x == 60 ? curve.move(to: p) : curve.addLine(to: p)
}
let stroke = curve.copy(strokingWithWidth: 30, lineCap: .round, lineJoin: .round, miterLimit: 10)
let grad = CGGradient(colorsSpace: cs, colors: [rgb(0xFF8A4C), rgb(0xFFB547), rgb(0x3DD6B5), rgb(0x4FB3FF)] as CFArray,
                      locations: [0, 0.35, 0.7, 1])!
// Brillo.
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 40, color: rgb(0xFFB547, 0.55))
ctx.addPath(stroke); ctx.setFillColor(rgb(0xFFB547)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(stroke); ctx.clip()
ctx.drawLinearGradient(grad, start: CGPoint(x: 100, y: 0), end: CGPoint(x: 924, y: 0), options: [])
ctx.restoreGState()

// Nodos.
let nodeColors: [UInt32] = [0xFF8A4C, 0xF5C542, 0x4FB3FF]
for (i, t) in [0.2, 0.52, 0.82].enumerated() {
    let x = 100 + 824 * CGFloat(t), y = curveY(x)
    let outer = CGRect(x: x - 44, y: y - 44, width: 88, height: 88)
    ctx.setFillColor(rgb(0x0C0E12)); ctx.fillEllipse(in: outer)
    ctx.setStrokeColor(rgb(nodeColors[i])); ctx.setLineWidth(16); ctx.strokeEllipse(in: outer.insetBy(dx: 8, dy: 8))
    ctx.setFillColor(rgb(0xFFFFFF)); ctx.fillEllipse(in: CGRect(x: x - 12, y: y - 12, width: 24, height: 24))
}
ctx.restoreGState()

// Borde sutil.
ctx.addPath(CGPath(roundedRect: plate.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 184, cornerHeight: 184, transform: nil))
ctx.setStrokeColor(rgb(0xFFFFFF, 0.10)); ctx.setLineWidth(3); ctx.strokePath()

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
