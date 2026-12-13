import AppKit
import SwiftUI

/// Aviso flotante breve (como el de volumen de macOS) para confirmar atajos y cambios de salida
/// aunque la ventana esté cerrada.
@MainActor
enum HUD {
    private static var panel: NSPanel?
    private static var hideWork: DispatchWorkItem?

    static func show(_ text: String, icon: String) {
        let p = panel ?? makePanel()
        panel = p
        let host = NSHostingView(rootView: HUDView(text: text, icon: icon))
        let size = host.fittingSize
        p.contentView = host
        p.setContentSize(size)
        if let screen = NSScreen.main?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: screen.midX - size.width / 2, y: screen.minY + 120))
        }
        p.alphaValue = 1
        p.orderFrontRegardless()

        hideWork?.cancel()
        let work = DispatchWorkItem {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.35
                p.animator().alphaValue = 0
            } completionHandler: {
                MainActor.assumeIsolated { if p.alphaValue == 0 { p.orderOut(nil) } }
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
    }

    private static func makePanel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        return p
    }
}

private struct HUDView: View {
    let text: String
    let icon: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent)
            Text(text).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(Color(hex: 0x12151A).opacity(0.94), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.chipBorder))
        .padding(10)
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
        .fixedSize()
    }
}
