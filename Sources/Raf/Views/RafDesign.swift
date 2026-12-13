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

    /// A settled entrance for major surfaces: no overshoot or long tail.
    static var surfaceOpen: Animation {
        reducesMotion ? .easeInOut(duration: 0.18) : .spring(response: 0.36, dampingFraction: 1)
    }

    /// A quicker, controlled exit so content clears before its container closes.
    static var surfaceClose: Animation {
        reducesMotion ? .easeInOut(duration: 0.14) : .spring(response: 0.3, dampingFraction: 0.94)
    }

    /// Bring content in after its surface has started opening; fade only when
    /// Reduce Motion is enabled so controls never outrun the panel edge.
    static var contentIn: Animation {
        reducesMotion ? .easeOut(duration: 0.15).delay(0.08) : .easeOut(duration: 0.22).delay(0.14)
    }

    static let contentOut = Animation.easeOut(duration: 0.1)

    /// Height-morph sync with the animated window resize (see above).
    static let morphHeight: Animation = .easeInOut(duration: 0.22)
    /// Width-morph for the closed island growing/shrinking wings.
    static let morphWidth: Animation = .easeInOut(duration: 0.25)
    /// List insert/remove sync, matched to the window resize.
    static let listSync: Animation = .easeInOut(duration: 0.22)
    /// Micro-interactions: hovers, icon buttons, chips.
    static var snappy: Animation {
        reducesMotion ? .easeInOut(duration: 0.16) : .spring(response: 0.34, dampingFraction: 0.86)
    }
    /// Larger surface changes that do not affect layout size.
    static var gentle: Animation {
        reducesMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.46, dampingFraction: 0.9)
    }
    /// Playful pops: drop-target feedback, badges, checkmarks.
    static var pop: Animation {
        reducesMotion ? .easeOut(duration: 0.16) : .spring(response: 0.28, dampingFraction: 0.62)
    }
    /// Short fades.
    static var micro: Animation {
        .easeOut(duration: 0.16)
    }
}

enum RafRadius {
    static let row: CGFloat = 12
    static let card: CGFloat = 14
    static let inner: CGFloat = 10
    static let chip: CGFloat = 8
    static let pill: CGFloat = 999
}

/// The accent gradient used for active chrome (header brand tile,
/// selected states). Follows the user's system accent color.
extension LinearGradient {
    static var rafAccent: LinearGradient {
        LinearGradient(
            colors: [Color.accentColor, Color.accentColor.opacity(0.55)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Purple-to-blue brand gradient (Intelligence surfaces).
    static var rafIntelligence: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.62, green: 0.35, blue: 0.98),
                Color(red: 0.20, green: 0.55, blue: 1.0),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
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

/// Uniform circular glass icon button used across the header, footer,
/// bars, and chat chrome. Active state is an accent gradient fill with
/// a white glyph; idle is a faint glass disc that brightens and grows
/// slightly on hover. Presses shrink via `RafPressButtonStyle`.
struct RafIconButton: View {
    let systemImage: String
    var size: CGFloat = 28
    var iconSize: CGFloat = 11.5
    var isActive: Bool = false
    /// Idle glyph tint; nil means the standard white that brightens on hover.
    var tint: Color?
    /// Two-stop gradient for the active fill; defaults to the accent pair.
    var activeGradientColors: [Color]?
    var help: String?
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: size, height: size)
                .background { background }
                .overlay { Circle().strokeBorder(strokeColor, lineWidth: 1) }
                .scaleEffect(isActive || RafAnimation.reducesMotion ? 1 : (isHovered ? 1.04 : 1))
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
        if isActive { return .white }
        if let tint { return tint }
        return Color.white.opacity(isHovered ? 0.95 : 0.72)
    }

    @ViewBuilder
    private var background: some View {
        if isActive {
            Circle().fill(activeGradient)
        } else {
            Circle().fill(Color.white.opacity(isHovered ? 0.14 : 0.07))
        }
    }

    private var activeGradient: LinearGradient {
        if let colors = activeGradientColors, colors.count >= 2 {
            return LinearGradient(
                colors: colors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        return .rafAccent
    }

    private var strokeColor: Color {
        if isActive { return Color.white.opacity(0.22) }
        return Color.white.opacity(isHovered ? 0.16 : 0.07)
    }
}
