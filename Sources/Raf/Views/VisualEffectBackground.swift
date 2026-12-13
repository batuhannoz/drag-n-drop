import AppKit
import SwiftUI

/// Opaque #000000 background that cannot pick up wallpaper tinting,
/// vibrancy, or a changing effective appearance.
struct PureBlackBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> OpaqueBlackView {
        let view = OpaqueBlackView()
        view.applyPureBlack()
        return view
    }

    func updateNSView(_ nsView: OpaqueBlackView, context: Context) {
        nsView.applyPureBlack()
    }
}

final class OpaqueBlackView: NSView {
    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        dirtyRect.fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyPureBlack()
    }

    func applyPureBlack() {
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        layer?.isOpaque = true
        layer?.backgroundColor = NSColor.black.cgColor
        needsDisplay = true
    }
}

/// Frosted-glass dark vibrancy background for the floating island.
struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .hudWindow
        nsView.state = .active
    }
}

/// Native macOS Liquid Glass on macOS 26+, with a dark translucent fallback on earlier releases.
struct LiquidGlassBackground: View {
    var body: some View {
        ZStack {
            if #available(macOS 26.0, *) {
                Color.clear
                    .glassEffect(.regular.tint(Color.black.opacity(0.16)), in: IslandShape())
                    .environment(\.colorScheme, .dark)
            } else {
                ZStack {
                    VisualEffectBackground()
                    LinearGradient(
                        colors: [Color.white.opacity(0.14), Color.clear, Color.white.opacity(0.05)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                }
            }

            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.66), location: 0.0),
                    .init(color: Color.black.opacity(0.38), location: 0.22),
                    .init(color: Color.black.opacity(0.12), location: 0.5),
                    .init(color: Color.clear, location: 0.72),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)

            // Specular sheen along the top edge: the fake "glass thickness"
            // highlight that sells the material depth without a border.
            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(0.13), location: 0.0),
                    .init(color: Color.white.opacity(0.04), location: 0.14),
                    .init(color: Color.clear, location: 0.3),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }
}
