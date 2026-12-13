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
    /// Borde de color: marca una sección colapsada que sigue en uso.
    var highlight: Color?
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(highlight.map { $0.opacity(0.55) } ?? Theme.border))
    }
}

extension View {
    func panel(padding: CGFloat = 16, highlight: Color? = nil) -> some View {
        modifier(PanelModifier(padding: padding, highlight: highlight))
    }
}

// MARK: - Secciones colapsables

/// Secciones que se pueden colapsar. Colapsar sólo oculta los controles: la función sigue funcionando.
enum SectionKey: String, CaseIterable {
    case fuentes, automatizacion, nivel, ecualizador, efectos, espacial, mejoras, bandas, banda, tono
    var storageKey: String { "seccion.\(rawValue).colapsada" }

    static func setAll(collapsed: Bool) {
        withAnimation(.easeInOut(duration: 0.2)) {
            for k in allCases { UserDefaults.standard.set(collapsed, forKey: k.storageKey) }
        }
    }
}

/// Chevron para colapsar/expandir.
struct CollapseButton: View {
    @Binding var collapsed: Bool

    var body: some View {
        Button { withAnimation(.easeInOut(duration: 0.2)) { collapsed.toggle() } } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .bold))
                .rotationEffect(.degrees(collapsed ? -90 : 0))
                .frame(width: 24, height: 24)
                .foregroundStyle(Theme.muted)
                .background(Theme.chip, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.chipBorder))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(collapsed ? "Mostrar los controles" : "Ocultar los controles (la función sigue funcionando)")
        .accessibilityLabel(collapsed ? "Expandir sección" : "Colapsar sección")
    }
}

/// Indicador de estado: punto + texto. Con `active` se pinta del color de la sección.
struct StatusPill: View {
    let active: Bool
    let text: String
    var tint: Color = Theme.green

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(active ? tint : Theme.dim.opacity(0.6)).frame(width: 6, height: 6)
            Text(text).font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.tail)
        }
        .padding(.horizontal, 8)
        .frame(height: 20)
        .foregroundStyle(active ? tint : Theme.dim)
        .background(active ? tint.opacity(0.14) : Theme.chip, in: Capsule())
        .help(text)
    }
}

/// Encabezado de panel colapsable: título, controles propios y chevron.
/// Colapsado, muestra debajo si la función está en uso y un resumen de su ajuste.
struct CollapsibleHeader<Trailing: View>: View {
    let title: String
    @Binding var collapsed: Bool
    var active: Bool
    var summary: String
    var tint: Color = Theme.green
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SectionLabel(title)
                    .layoutPriority(-1)
                Spacer(minLength: 8)
                trailing
                CollapseButton(collapsed: $collapsed)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { withAnimation(.easeInOut(duration: 0.2)) { collapsed.toggle() } }
            if collapsed {
                StatusPill(active: active, text: summary, tint: tint)
            }
        }
    }
}

extension CollapsibleHeader where Trailing == EmptyView {
    init(title: String, collapsed: Binding<Bool>, active: Bool, summary: String, tint: Color = Theme.green) {
        self.init(title: title, collapsed: collapsed, active: active, summary: summary, tint: tint) { EmptyView() }
    }
}

struct SectionLabel: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.6)
            .lineLimit(1)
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
            .lineLimit(1)
            .fixedSize()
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

/// Coloca las vistas en filas y salta a la siguiente cuando no caben (para grupos de chips).
struct FlowLayout: Layout {
    var spacing: CGFloat = 4
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let w = rows.map(\.width).max() ?? 0
        let h = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width.map { min($0, w) } ?? w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for i in row.indices {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var cur = Row()
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            let needed = cur.indices.isEmpty ? size.width : cur.width + spacing + size.width
            if needed > width && !cur.indices.isEmpty {
                rows.append(cur)
                cur = Row(indices: [i], width: size.width, height: size.height)
            } else {
                cur.indices.append(i); cur.width = needed; cur.height = max(cur.height, size.height)
            }
        }
        if !cur.indices.isEmpty { rows.append(cur) }
        return rows
    }
}
