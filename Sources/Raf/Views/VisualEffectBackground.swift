import AppKit
import SwiftUI

/// Opaque #000000 background unaffected by macOS wallpaper tinting.
struct PureBlackBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.isOpaque = true
        view.layer?.backgroundColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1).cgColor
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        nsView.layer?.isOpaque = true
        nsView.layer?.backgroundColor = NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1).cgColor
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

/// Liquid Glass background on macOS 26+, with a dark translucent fallback on earlier releases.
struct LiquidGlassBackground: View {
    var body: some View {
        ZStack {
            if #available(macOS 26.0, *) {
                Color.clear
                    .glassEffect(.regular, in: IslandShape())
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
                    .init(color: Color.black.opacity(0.95), location: 0.0),
                    .init(color: Color.black.opacity(0.55), location: 0.22),
                    .init(color: Color.clear, location: 0.55)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }
}
