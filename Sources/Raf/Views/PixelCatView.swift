import SwiftUI

/// Crisp 12x10 pixel-art cat rendered on a SwiftUI Canvas.
/// Supports walking (alternating leg frames), eating (head lowered + pixel fish),
/// sleeping (curled body), stretching, playing (batting a yarn ball), and
/// grooming (licking a raised paw).
struct PixelCatView: View {
    let action: IslandCatController.Action
    let stepPhase: Bool
    let facingRight: Bool
    var fur: CatFurColor = .white
    /// Music is playing: bob along to the rhythm (unless asleep/fleeing).
    var dance: Bool = false
    /// Just petted: happy face with floating hearts.
    var loved: Bool = false

    private var dancingActive: Bool {
        dance && action != .sleeping && action != .fleeing && !loved
    }

    private var lovedActive: Bool {
        loved && action != .fleeing
    }

    private var furColor: Color {
        switch fur {
        case .white: return .white
        case .orange: return Color(red: 0.96, green: 0.62, blue: 0.28)
        case .grey: return Color(white: 0.62)
        case .black: return Color(white: 0.34)
        }
    }

    private var eyeColor: Color {
        // Amber eyes so the black cat stays readable on the black island.
        fur == .black ? Color(red: 0.85, green: 0.7, blue: 0.25) : .black
    }

    var body: some View {
        HStack(spacing: 3) {
            if action == .eating, !facingRight {
                fishView
            }

            if action == .playing, !facingRight {
                yarnView
            }

            Canvas { context, _ in
                let p: CGFloat = 1.6
                let grid = displayGrid
                let cols = grid.first?.count ?? 12

                for (y, row) in grid.enumerated() {
                    for (x, cell) in row.enumerated() where cell != 0 {
                        let drawX = facingRight ? CGFloat(cols - 1 - x) * p : CGFloat(x) * p
                        let rect = CGRect(x: drawX, y: CGFloat(y) * p, width: p, height: p)
                        let color: Color =
                            cell == 2
                            ? eyeColor
                            : (cell == 3 ? Color(red: 1.0, green: 0.65, blue: 0.7) : furColor)
                        context.fill(Path(rect), with: .color(color))
                    }
                }
            }
            .frame(width: 20, height: 16)
            .offset(y: dancingActive && stepPhase ? -1.5 : 0)
            .animation(.linear(duration: 0.16), value: stepPhase)

            if action == .eating, facingRight {
                fishView
            }

            if action == .playing, facingRight {
                yarnView
            }

            if lovedActive {
                heartsView
            } else if dancingActive {
                musicNotesView
            }

            if action == .fleeing {
                angerView
            }

            if action == .sleeping {
                VStack(spacing: -2) {
                    Text(stepPhase ? "Z" : "z")
                        .font(.system(size: 7, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(stepPhase ? 0.9 : 0.4))
                        .offset(x: stepPhase ? 2 : 0, y: stepPhase ? -3 : 0)
                    Text(stepPhase ? "z" : "Z")
                        .font(.system(size: 6, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(stepPhase ? 0.5 : 0.85))
                        .offset(x: stepPhase ? -1 : 1, y: stepPhase ? -1 : 1)
                }
                .animation(.easeInOut(duration: 0.35), value: stepPhase)
                .offset(y: -4)
            }
        }
    }

    /// Floating pixel hearts while the cat is petted.
    private var heartsView: some View {
        HStack(spacing: 2) {
            heartPixel(size: 5, raised: true)
            heartPixel(size: 7, raised: false)
            heartPixel(size: 5, raised: true)
        }
        .offset(y: stepPhase ? -7 : -4)
        .animation(.easeInOut(duration: 0.2), value: stepPhase)
    }

    private func heartPixel(size: CGFloat, raised: Bool) -> some View {
        Canvas { context, _ in
            let p = size / 5
            let heart: [[Int]] = [
                [0, 1, 0, 1, 0],
                [1, 1, 1, 1, 1],
                [1, 1, 1, 1, 1],
                [0, 1, 1, 1, 0],
                [0, 0, 1, 0, 0],
            ]
            for (y, row) in heart.enumerated() {
                for (x, cell) in row.enumerated() where cell == 1 {
                    context.fill(
                        Path(CGRect(x: CGFloat(x) * p, y: CGFloat(y) * p, width: p, height: p)),
                        with: .color(Color(red: 1.0, green: 0.35, blue: 0.5))
                    )
                }
            }
        }
        .frame(width: size, height: size)
        .offset(y: raised ? -2 : 0)
    }

    /// Musical notes bobbing above the head while dancing along to music.
    private var musicNotesView: some View {
        Text(stepPhase ? "♪ ♫" : "♫ ♪")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(Color(red: 1.0, green: 0.65, blue: 0.7))
            .offset(y: stepPhase ? -8 : -5)
            .animation(.easeInOut(duration: 0.16), value: stepPhase)
    }

    /// Red anger vein (💢) pulsing above the head while fleeing.
    private var angerView: some View {
        Canvas { context, _ in
            let p: CGFloat = 1.4
            let vein: [[Int]] = [
                [1, 0, 1, 0, 1],
                [0, 1, 1, 1, 0],
                [1, 1, 1, 1, 1],
                [0, 1, 1, 1, 0],
                [1, 0, 1, 0, 1],
            ]
            for (y, row) in vein.enumerated() {
                for (x, cell) in row.enumerated() where cell == 1 {
                    context.fill(
                        Path(CGRect(x: CGFloat(x) * p, y: CGFloat(y) * p, width: p, height: p)),
                        with: .color(.red)
                    )
                }
            }
        }
        .frame(width: 7, height: 7)
        .scaleEffect(stepPhase ? 1.2 : 0.9)
        .animation(.easeInOut(duration: 0.12), value: stepPhase)
        .offset(y: -6)
    }

    /// Pink yarn ball the cat bats at while playing; bounces with stepPhase.
    private var yarnView: some View {
        Canvas { context, _ in
            let p: CGFloat = 1.5
            let ball: [[Int]] = [
                [0, 3, 3, 0],
                [3, 1, 3, 3],
                [3, 3, 1, 3],
                [0, 3, 3, 0],
            ]
            for (y, row) in ball.enumerated() {
                for (x, cell) in row.enumerated() where cell != 0 {
                    context.fill(
                        Path(CGRect(x: CGFloat(x) * p, y: CGFloat(y) * p, width: p, height: p)),
                        with: .color(cell == 3 ? Color(red: 1.0, green: 0.45, blue: 0.65) : .white)
                    )
                }
            }
        }
        .frame(width: 6, height: 6)
        .offset(y: stepPhase ? 1 : 5)
        .animation(.easeInOut(duration: 0.18), value: stepPhase)
    }

    private var fishView: some View {
        Canvas { context, _ in
            let p: CGFloat = 1.5
            let fish: [[Int]] = [
                [0, 1, 1, 0, 1],
                [1, 1, 1, 1, 1],
                [0, 1, 1, 0, 1],
            ]
            for (y, row) in fish.enumerated() {
                for (x, cell) in row.enumerated() where cell == 1 {
                    context.fill(
                        Path(CGRect(x: CGFloat(x) * p, y: CGFloat(y) * p, width: p, height: p)),
                        with: .color(.orange)
                    )
                }
            }
        }
        .frame(width: 8, height: 5)
        .offset(y: 4)
    }

    /// Grid actually drawn: petted/dancing poses override the base action
    /// (except while sleeping or fleeing, which keep their own poses).
    private var displayGrid: [[Int]] {
        if lovedActive, action != .sleeping {
            return lovedGrid
        }
        if dancingActive {
            return dancingGrid
        }
        return currentGrid
    }

    /// Head bobbing one row down on alternating phases, paws up.
    private var dancingGrid: [[Int]] {
        if stepPhase {
            return [
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
                [0, 1, 0, 1, 0, 0, 0, 0, 0, 0, 1, 0],
                [0, 1, 1, 1, 0, 0, 0, 0, 0, 1, 0, 0],
                [1, 1, 2, 1, 1, 1, 1, 1, 1, 0, 0, 0],
                [0, 1, 1, 3, 1, 1, 1, 1, 1, 0, 0, 0],
                [0, 0, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0],
                [0, 0, 1, 0, 1, 0, 1, 0, 0, 0, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            ]
        } else {
            return [
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0],
                [0, 1, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0],
                [0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                [0, 1, 2, 1, 1, 1, 1, 1, 1, 0, 0, 0],
                [0, 1, 1, 3, 1, 1, 1, 1, 1, 0, 0, 0],
                [0, 0, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0],
                [0, 0, 1, 0, 1, 0, 1, 0, 0, 0, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            ]
        }
    }

    /// Happy sitting pose with closed eyes and pink cheeks.
    private var lovedGrid: [[Int]] {
        [
            [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
            [0, 1, 0, 1, 0, 0, 0, 0, 0, 0, 1, 0],
            [0, 1, 1, 1, 0, 0, 0, 0, 0, 1, 0, 0],
            [0, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0],
            [3, 1, 1, 3, 1, 1, 1, 1, 1, 0, 0, 0],
            [0, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0],
            [0, 0, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0],
            [0, 0, 0, 1, 0, 0, 1, 0, 0, 0, 0, 0],
            [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        ]
    }

    // 0 = empty, 1 = fur, 2 = eye, 3 = pink nose/ear
    private var currentGrid: [[Int]] {
        switch action {
        case .sleeping:
            return [
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                [0, 0, 1, 0, 1, 0, 0, 0, 0, 0, 0, 0],
                [0, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0],
                [0, 1, 2, 1, 2, 1, 1, 1, 1, 1, 0, 0],
                [0, 1, 1, 3, 1, 1, 1, 1, 1, 1, 1, 0],
                [0, 0, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            ]

        case .eating:
            let headDown = stepPhase
            return [
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0],
                [0, 0, 0, 1, 1, 1, 1, 1, 1, 0, 0, 0],
                [0, 1, 0, 1, 1, 1, 1, 1, 1, 0, 0, 0],
                [1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0],
                [1, 2, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0],
                [0, 3, 1, 0, 1, 0, 0, 1, 0, 0, 0, 0],
                [0, 0, 0, 0, headDown ? 1 : 0, 0, 0, 1, 0, 0, 0, 0],
            ]

        case .stretching:
            return [
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0],
                [0, 1, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0],
                [0, 1, 1, 1, 0, 0, 0, 1, 1, 1, 0, 0],
                [0, 1, 2, 1, 1, 1, 1, 1, 1, 0, 0, 0],
                [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0],
                [1, 1, 1, 0, 0, 0, 0, 1, 0, 1, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 1, 0, 1, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            ]

        case .playing:
            // Sitting up, front paw reaching toward the yarn ball in front.
            // The raised paw swaps sides with stepPhase (batting motion).
            if stepPhase {
                return [
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
                    [1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0],
                    [1, 1, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0],
                    [0, 1, 1, 1, 0, 0, 0, 0, 0, 1, 0, 0],
                    [0, 1, 2, 1, 1, 1, 1, 1, 1, 0, 0, 0],
                    [0, 1, 1, 3, 1, 1, 1, 1, 1, 0, 0, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0],
                    [0, 0, 0, 1, 0, 0, 1, 0, 0, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                ]
            } else {
                return [
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0],
                    [0, 1, 0, 1, 0, 0, 0, 0, 0, 1, 0, 0],
                    [0, 1, 1, 1, 0, 0, 0, 0, 0, 1, 0, 0],
                    [1, 1, 2, 1, 1, 1, 1, 1, 1, 0, 0, 0],
                    [1, 1, 1, 3, 1, 1, 1, 1, 1, 0, 0, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0],
                    [0, 0, 0, 1, 0, 0, 1, 0, 0, 0, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                ]
            }

        case .grooming:
            // Head lowered to a raised front paw; pink tongue flicks out
            // (cell 3 at the paw) on alternating phases.
            let tongue: Int = stepPhase ? 3 : 0
            return [
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0],
                [0, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0],
                [0, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0],
                [tongue, 1, 2, 1, 1, 1, 1, 1, 1, 0, 0, 0],
                [0, 1, 1, 3, 1, 1, 1, 1, 1, 0, 0, 0],
                [0, 0, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0],
                [0, 0, 0, 1, 0, 0, 1, 0, 0, 0, 0, 0],
                [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
            ]

        case .walking, .fleeing:
            if stepPhase {
                return [
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1],
                    [0, 1, 0, 1, 0, 0, 0, 0, 0, 0, 1, 0],
                    [0, 1, 1, 1, 0, 0, 0, 0, 0, 1, 0, 0],
                    [0, 1, 2, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 1, 1, 3, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0],
                    [0, 0, 1, 0, 1, 0, 0, 1, 0, 1, 0, 0],
                    [0, 1, 0, 0, 0, 1, 1, 0, 0, 0, 1, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                ]
            } else {
                return [
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0],
                    [0, 1, 0, 1, 0, 0, 0, 0, 0, 0, 1, 0],
                    [0, 1, 1, 1, 0, 0, 0, 0, 0, 1, 0, 0],
                    [0, 1, 2, 1, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 1, 1, 3, 1, 1, 1, 1, 1, 1, 0, 0],
                    [0, 0, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0],
                    [0, 0, 1, 0, 1, 0, 0, 1, 0, 1, 0, 0],
                    [0, 0, 1, 0, 1, 0, 0, 1, 0, 1, 0, 0],
                    [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
                ]
            }
        }
    }
}
