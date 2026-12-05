import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xff) / 255,
                  green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255,
                  opacity: alpha)
    }
}

enum Theme {
    static let window = Color(hex: 0x0C0E12)
    static let panel = Color(hex: 0x12151A)
    static let border = Color(hex: 0x1F242C)
    static let field = Color(hex: 0x0F1216)
    static let chip = Color(hex: 0x1A1E25)
    static let chipBorder = Color(hex: 0x2A303A)
    static let graphBG = Color(hex: 0x090B0E)
    static let text = Color(hex: 0xE7EAF0)
    static let muted = Color(hex: 0x9AA3B2)
    static let dim = Color(hex: 0x8E97A6)
    static let accent = Color(hex: 0xFFB547)
    static let blue = Color(hex: 0x4FA8FF)
    static let green = Color(hex: 0x6FD99A)
    static let red = Color(hex: 0xFF5F57)
    static let track = Color(hex: 0x252B34)

    static let bands: [Color] = [0xFF8A4C, 0xF5C542, 0x9BE15D, 0x3DD6B5, 0x4FB3FF, 0x8C8CFF, 0xD77BFF, 0xFF6FA8, 0xFFB86B, 0x6EE7F0]
        .map { Color(hex: $0) }
    static func band(_ i: Int) -> Color { bands[i % bands.count] }

    static let mono = Font.system(size: 12, design: .monospaced)
}

struct PanelModifier: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.border))
    }
}

extension View {
    func panel(padding: CGFloat = 16) -> some View { modifier(PanelModifier(padding: padding)) }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(Theme.dim)
    }
}

/// Botón tipo "chip" con estado seleccionado.
struct ChipStyle: ButtonStyle {
    var selected = false
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11 : 12, weight: .medium))
            .padding(.horizontal, compact ? 8 : 12)
            .frame(minHeight: compact ? 26 : 30)
            .foregroundStyle(selected ? Color(hex: 0x16120A) : Color(hex: 0xC9D0DB))
            .background(selected ? Theme.accent : Theme.chip, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? Theme.accent : Theme.chipBorder))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Rectangle())
    }
}

struct SwitchToggle: View {
    @Binding var isOn: Bool
    var tint: Color = Theme.accent
    var body: some View {
        Toggle("", isOn: $isOn)
            .toggleStyle(.switch)
            .tint(tint)
            .labelsHidden()
            .controlSize(.small)
    }
}
