import SwiftUI

/// Crisp 12x10 pixel-art cat rendered on a SwiftUI Canvas.
/// Supports walking (alternating leg frames), eating (head lowered + pixel fish),
/// sleeping (curled body), and stretching.
struct PixelCatView: View {
    let action: IslandCatController.Action
    let stepPhase: Bool
    let facingRight: Bool

    var body: some View {
        HStack(spacing: 3) {
            if action == .eating {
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

            Canvas { context, _ in
                let p: CGFloat = 1.6
                let grid = currentGrid
                let cols = grid.first?.count ?? 12

                for (y, row) in grid.enumerated() {
                    for (x, cell) in row.enumerated() where cell != 0 {
                        let drawX = facingRight ? CGFloat(x) * p : CGFloat(cols - 1 - x) * p
                        let rect = CGRect(x: drawX, y: CGFloat(y) * p, width: p, height: p)
                        let color: Color =
                            cell == 2 ? .black : (cell == 3 ? Color(red: 1.0, green: 0.65, blue: 0.7) : .white)
                        context.fill(Path(rect), with: .color(color))
                    }
                }
            }
            .frame(width: 20, height: 16)

            if action == .sleeping {
                Text(stepPhase ? "zZ" : "Zz")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.8))
            }
        }
    }

    // 0 = empty, 1 = white fur, 2 = dark eye, 3 = pink nose/ear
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

        case .walking:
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
