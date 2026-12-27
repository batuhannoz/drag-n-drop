import AppKit
import SwiftUI

/// Shared Liquid Glass design tokens for the whole app.
///
/// The island's size morph has two hard invariants that live outside
/// this file and must not be "modernized" away: the window resize in
/// `ShelfController` runs a 0.22s ease-in-out, so the height sync
/// animation here stays `easeInOut(0.22)`, and the width morph stays
/// `easeInOut(0.25)`. Everything that does not change layout size —
/// hovers, presses, toasts, badges — uses the springs below, which is
/// what keeps the redesign animated without layout jitter.
enum RafAnimation {
    /// Follow macOS accessibility preferences for large and small motion.
    static var reducesMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Dynamic Island style opening: one small, soft overshoot.
    static var surfaceOpen: Animation {
        reducesMotion ? .easeInOut(duration: 0.18) : .spring(duration: 0.45, bounce: 0.18)
    }

    /// Closing is quicker and never bounces.
    static var surfaceClose: Animation {
        reducesMotion ? .easeInOut(duration: 0.14) : .spring(duration: 0.36, bounce: 0)
    }

    /// Content materializes just after the surface starts opening.
    static var contentIn: Animation {
        reducesMotion ? .easeOut(duration: 0.15).delay(0.08) : .spring(duration: 0.38, bounce: 0).delay(0.07)
    }

    static let contentOut = Animation.easeOut(duration: 0.12)

    /// Height-morph sync with the animated window resize (see above).
    static let morphHeight: Animation = .easeInOut(duration: 0.22)
    /// Width-morph for the closed island growing/shrinking wings.
    static let morphWidth: Animation = .spring(duration: 0.4, bounce: 0.15)
    /// List insert/remove sync, matched to the window resize.
    static let listSync: Animation = .easeInOut(duration: 0.22)
    /// Micro-interactions: hovers, icon buttons, chips.
    static var snappy: Animation {
        reducesMotion ? .easeInOut(duration: 0.16) : .snappy(duration: 0.25)
    }
    /// Larger surface changes that do not affect layout size.
    static var gentle: Animation {
        reducesMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.4)
    }
    /// Playful pops: drop-target feedback, badges, checkmarks.
    static var pop: Animation {
        reducesMotion ? .easeOut(duration: 0.16) : .spring(duration: 0.3, bounce: 0.3)
    }
    /// Short fades.
    static var micro: Animation {
        .easeOut(duration: 0.16)
    }
}

/// Corner radii, concentric with the expanded island: its 28pt corner
/// minus the 8–12pt gutter gives the grouped surfaces, and so on inward.
enum RafRadius {
    static let row: CGFloat = 10
    static let card: CGFloat = 16
    static let inner: CGFloat = 10
    static let chip: CGFloat = 8
    static let pill: CGFloat = 999
}

/// Apple's dark-appearance label, fill and separator values. The island is
/// always dark, so these are fixed rather than appearance-resolved.
enum RafColor {
    static let label = Color.white
    static let secondaryLabel = Color(.sRGB, red: 0.92, green: 0.92, blue: 0.96, opacity: 0.6)
    static let tertiaryLabel = Color(.sRGB, red: 0.92, green: 0.92, blue: 0.96, opacity: 0.3)
    static let fill = Color(.sRGB, red: 0.47, green: 0.47, blue: 0.5, opacity: 0.32)
    static let tertiaryFill = Color(.sRGB, red: 0.46, green: 0.46, blue: 0.5, opacity: 0.24)
    static let quaternaryFill = Color(.sRGB, red: 0.46, green: 0.46, blue: 0.5, opacity: 0.18)
    static let separator = Color(.sRGB, red: 0.33, green: 0.33, blue: 0.35, opacity: 0.6)
}

extension View {
    /// Grouped surface behind one section of the expanded island.
    func rafSection() -> some View {
        background {
            RoundedRectangle(cornerRadius: RafRadius.card, style: .continuous)
                .fill(RafColor.quaternaryFill)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
        }
    }
}

/// The accent gradient used for active chrome (header brand tile,
/// selected states). Follows the user's system accent color.
extension LinearGradient {
    static var rafAccent: LinearGradient {
        LinearGradient(colors: [.accentColor, .accentColor], startPoint: .top, endPoint: .bottom)
    }

    /// Intelligence surfaces use the same flat accent as everything else.
    static var rafIntelligence: LinearGradient { rafAccent }
}

/// Press feedback for plain icon buttons: a quick shrink that springs
/// back, instead of the default no-change press state.
struct RafPressButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.92

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !RafAnimation.reducesMotion ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(RafAnimation.snappy, value: configuration.isPressed)
    }
}

/// Frosted glass card surface: a vertical white gradient fill with a
/// hairline top-light stroke. `highlighted` is the selected/active
/// state (accent wash + stronger stroke + soft glow).
struct RafGlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = RafRadius.card
    var highlighted: Bool = false
    var elevated: Bool = false

    func body(content: Content) -> some View {
        content
            .background {
                cardSurface
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(strokeColor, lineWidth: highlighted ? 1.25 : 1)
            }
    }

    @ViewBuilder
    private var cardSurface: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            shape
                .fill(.clear)
                .glassEffect(
                    .regular.tint(highlighted ? Color.accentColor.opacity(0.22) : Color.black.opacity(0.22)),
                    in: shape
                )
                .shadow(color: shadowColor, radius: elevated ? 10 : 6, y: elevated ? 4 : 2)
        } else {
            shape
                .fill(backgroundFill)
                .shadow(color: shadowColor, radius: elevated ? 10 : 6, y: elevated ? 4 : 2)
        }
    }

    private var backgroundFill: LinearGradient {
        if highlighted {
            return LinearGradient(
                colors: [
                    Color.accentColor.opacity(0.22),
                    Color.accentColor.opacity(0.10),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return LinearGradient(
            colors: [Color.white.opacity(0.09), Color.white.opacity(0.035)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var strokeColor: Color {
        highlighted
            ? Color.accentColor.opacity(0.7)
            : Color.white.opacity(0.08)
    }

    private var shadowColor: Color {
        if highlighted {
            return Color.accentColor.opacity(0.22)
        }
        return elevated ? Color.black.opacity(0.28) : Color.black.opacity(0.14)
    }
}

extension View {
    /// Applies the shared glass card surface (see `RafGlassCardModifier`).
    func rafGlassCard(
        cornerRadius: CGFloat = RafRadius.card,
        highlighted: Bool = false,
        elevated: Bool = false
    ) -> some View {
        modifier(
            RafGlassCardModifier(
                cornerRadius: cornerRadius,
                highlighted: highlighted,
                elevated: elevated
            )
        )
    }
}

/// Uniform circular toolbar button: bare glyph at rest, a system fill on
/// hover, a tinted fill when its section is open.
struct RafIconButton: View {
    let systemImage: String
    var size: CGFloat = 28
    var iconSize: CGFloat = 13
    var isActive: Bool = false
    /// Idle glyph tint; nil means the secondary label color.
    var tint: Color?
    /// Tint of the active state; defaults to the system accent.
    var activeTint: Color = .accentColor
    var help: String?
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: .medium))
                .foregroundStyle(iconColor)
                .frame(width: size, height: size)
                .background { Circle().fill(background) }
                .contentShape(Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(RafPressButtonStyle())
        .onHover { hovering in
            withAnimation(RafAnimation.snappy) {
                isHovered = hovering
            }
        }
        .animation(RafAnimation.snappy, value: isActive)
        .help(help ?? "")
        .accessibilityLabel(help ?? "")
    }

    private var iconColor: Color {
        if isActive { return activeTint }
        if let tint { return tint }
        return isHovered ? RafColor.label : RafColor.secondaryLabel
    }

    private var background: Color {
        if isActive { return activeTint.opacity(isHovered ? 0.3 : 0.22) }
        return isHovered ? RafColor.tertiaryFill : .clear
    }
}
