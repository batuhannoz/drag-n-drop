import SwiftUI

enum PixelCatSpriteLayout {
    static let pixelSize: CGFloat = 1.6
    static let artworkWidth: CGFloat = 19.2
    static let artworkHeight: CGFloat = 16
    static let eatingColumns = 12
    static let eatingPixelSize: CGFloat = 1.6
    static let eatingCatLeadingInset = 2
    static let foodPixels: [(x: Int, y: Int)] = [
        (1, 6), (2, 6),
        (0, 7), (1, 7), (2, 7),
        (1, 8), (2, 8),
    ]

    static func catColumn(_ column: Int, facingRight: Bool) -> Int {
        let insetColumn = column + eatingCatLeadingInset
        return facingRight ? eatingColumns - 1 - insetColumn : insetColumn
    }

    static func foodColumn(_ column: Int, facingRight: Bool) -> Int {
        facingRight ? eatingColumns - 1 - column : column
    }
}

/// Crisp 12x10 pixel-art cat rendered on a SwiftUI Canvas.
/// Supports walking (alternating leg frames), eating (head lowered + pixel fish),
/// sleeping (curled body), stretching, playing (batting a yarn ball), and
/// grooming (licking a raised paw).
struct PixelCatView: View {
    let action: IslandCatController.Action
    let stepPhase: Bool
    let facingRight: Bool
    var fur: CatFurColor = .white
    /// Seasonal outfit drawn over the head (hat, flower, glasses, …).
    var outfit: CatOutfit = .none

    /// Hats come off while sleeping curled up or eating head-down.
    private var activeOutfit: CatOutfit {
        (action == .sleeping || action == .eating) ? .none : outfit
    }

    /// Music is playing: bob along to the rhythm (unless asleep/fleeing).
    var dance: Bool = false
    /// Just petted: happy face with floating hearts.
    var loved: Bool = false
    /// Seasonal ambient particles (snow, leaves, petals…) while walking.
    var ambientEnabled: Bool = true
    var animationIntensity: CatAnimationIntensity = .normal

    /// Drives the ambient particle drift (snow, leaves, petals, sparkles).
    @State private var ambientTick = 0
    @State private var sleepBreath = false
    @State private var lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

    /// Season-matched ambient effect; a bare cat still gets the current
    /// season's weather-so-far (snow in winter, leaves in autumn, …).
    private var ambientEffect: CatAmbientEffect {
        let source = outfit == .none ? CatOutfit.seasonalOutfit() : outfit
        return source.ambientEffect
    }

    private var ambientActive: Bool {
        ambientEnabled && action == .walking && ambientEffect != .none && !lowPowerMode
    }

    private var dancingActive: Bool {
        dance && action != .sleeping && action != .eating && action != .fleeing && !loved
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
        ZStack {
            if ambientActive {
                ambientCanvas
                    .frame(width: 44, height: 28)
            }

            spriteCanvas
                .overlay {
                    ZStack {
                        if activeOutfit != .none {
                            accessoryCanvas
                        }

                        if action == .sleeping {
                            sleepZsView
                                .offset(x: 3, y: -2)
                        }

                        if action == .playing {
                            yarnView
                                .offset(x: facingRight ? 6 : -6, y: 4)
                        }

                        if lovedActive {
                            heartsView
                                .scaleEffect(0.72)
                                .offset(y: -4)
                        } else if dancingActive {
                            musicNotesView
                                .offset(y: -2)
                        }

                        if action == .fleeing {
                            angerView
                                .offset(x: facingRight ? 4 : -4, y: -3)
                        }
                    }
                    .frame(width: 20, height: PixelCatSpriteLayout.artworkHeight)
                }
                .offset(y: dancingActive && stepPhase ? -1.5 * animationIntensity.motionScale : 0)
                .scaleEffect(
                    x: action == .sleeping
                        ? 1 - (sleepBreath ? 0.006 : 0) * animationIntensity.motionScale
                        : (action == .walking && stepPhase ? 1 + 0.012 * animationIntensity.motionScale : 1),
                    y: action == .sleeping
                        ? 1 + (sleepBreath ? 0.012 : 0) * animationIntensity.motionScale
                        : (action == .walking && stepPhase ? 1 - 0.035 * animationIntensity.motionScale : 1),
                    anchor: .bottom
                )
                .rotationEffect(
                    .degrees(action == .playing && stepPhase ? -3 : (action == .grooming && stepPhase ? 2 : 0)),
                    anchor: .bottom
                )
                .animation(RafAnimation.pop, value: stepPhase)
                .animation(.easeInOut(duration: 0.3), value: action)
                .animation(RafAnimation.gentle, value: dancingActive)
                .animation(.easeInOut(duration: 1.7), value: sleepBreath)
        }
        .frame(width: ambientActive ? 44 : 20, height: ambientActive ? 28 : PixelCatSpriteLayout.artworkHeight)
        .task(id: ambientActive) {
            guard ambientActive else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: animationIntensity.effectiveAmbientIntervalNanoseconds)
                guard !Task.isCancelled else { return }
                ambientTick += 1
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .task(id: action == .sleeping) {
            guard action == .sleeping else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_700_000_000)
                guard !Task.isCancelled else { return }
                sleepBreath.toggle()
            }
        }
    }

    private var spriteCanvas: some View {
        Canvas { context, _ in
            let eating = action == .eating
            let p = eating ? PixelCatSpriteLayout.eatingPixelSize : PixelCatSpriteLayout.pixelSize
            let grid = displayGrid

            for (y, row) in grid.enumerated() {
                for (x, cell) in row.enumerated() where cell != 0 {
                    let column: Int
                    if eating {
                        column = PixelCatSpriteLayout.catColumn(x, facingRight: facingRight)
                    } else {
                        column = facingRight ? 11 - x : x
                    }
                    let rect = CGRect(x: CGFloat(column) * p, y: CGFloat(y) * p, width: p, height: p)
                    let color: Color =
                        cell == 2
                        ? eyeColor
                        : (cell == 3 ? Color(red: 1.0, green: 0.65, blue: 0.7) : furColor)
                    context.fill(Path(rect), with: .color(color))
                }
            }

            if eating {
                for pixel in PixelCatSpriteLayout.foodPixels {
                    let column = PixelCatSpriteLayout.foodColumn(pixel.x, facingRight: facingRight)
                    let rect = CGRect(
                        x: CGFloat(column) * p,
                        y: CGFloat(pixel.y) * p,
                        width: p,
                        height: p
                    )
                    context.fill(Path(rect), with: .color(Color(red: 1.0, green: 0.62, blue: 0.22)))
                }

                let eyeColumn = PixelCatSpriteLayout.foodColumn(2, facingRight: facingRight)
                let eyeRect = CGRect(x: CGFloat(eyeColumn) * p, y: 7 * p, width: p, height: p)
                context.fill(Path(eyeRect), with: .color(Color(red: 0.24, green: 0.12, blue: 0.04)))
            }
        }
        .frame(width: PixelCatSpriteLayout.artworkWidth, height: PixelCatSpriteLayout.artworkHeight)
    }

    /// Sleep marks float above the sprite instead of taking horizontal
    /// HStack space, which used to shift the cat off its wing center.
    private var sleepZsView: some View {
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
        .offset(x: 10, y: -9)
    }

    /// Seasonal particles drifting around the walking cat, on a 44×28
    /// canvas behind it. Positions are deterministic functions of
    /// `ambientTick` (no randomness to re-roll per redraw): each particle
    /// falls/rises at its own speed and wraps around the canvas edges.
    private var ambientCanvas: some View {
        Canvas { context, size in
            let width = size.width
            let height = size.height
            let tick = CGFloat(ambientTick)

            for i in 0..<animationIntensity.ambientParticleCount {
                let seedX = CGFloat((i * 37 + 11) % 43)
                let seedY = CGFloat((i * 23 + 5) % 27)
                let wobble = sin(tick * 0.35 + CGFloat(i) * 1.7)

                switch ambientEffect {
                case .none:
                    break

                case .snow:
                    let y = (seedY + tick * (0.7 + CGFloat(i % 3) * 0.25)).truncatingRemainder(dividingBy: height)
                    let x = min(max(seedX + wobble * 1.5, 0), width - 2)
                    let s: CGFloat = i % 4 == 0 ? 2.2 : 1.4
                    context.fill(
                        Path(ellipseIn: CGRect(x: x, y: y, width: s, height: s)),
                        with: .color(.white.opacity(0.85))
                    )

                case .fallingLeaves, .spookyLeaves:
                    let y = (seedY + tick * (0.45 + CGFloat(i % 3) * 0.2)).truncatingRemainder(dividingBy: height)
                    let x = min(max(seedX + wobble * 3, 0), width - 4)
                    let flutter = (ambientTick / 3 + i) % 2 == 0
                    let leafWidth: CGFloat = flutter ? 4 : 2.4
                    let leafHeight: CGFloat = flutter ? 2.2 : 3.6
                    let palette: [Color] =
                        ambientEffect == .spookyLeaves
                        ? [
                            Color(red: 0.62, green: 0.45, blue: 0.95),
                            Color(red: 1.0, green: 0.55, blue: 0.15),
                            Color(red: 0.45, green: 0.3, blue: 0.75),
                        ]
                        : [
                            Color(red: 0.95, green: 0.55, blue: 0.2),
                            Color(red: 0.85, green: 0.35, blue: 0.18),
                            Color(red: 0.9, green: 0.68, blue: 0.25),
                        ]
                    context.fill(
                        Path(CGRect(x: x, y: y, width: leafWidth, height: leafHeight)),
                        with: .color(palette[i % palette.count])
                    )
                    // Stem pixel trailing the leaf.
                    context.fill(
                        Path(CGRect(x: x + leafWidth - 1, y: y - 1, width: 1.2, height: 1.2)),
                        with: .color(palette[(i + 1) % palette.count])
                    )

                case .petals:
                    let y = (seedY + tick * (0.4 + CGFloat(i % 3) * 0.18)).truncatingRemainder(dividingBy: height)
                    let x = min(max(seedX + wobble * 2.5, 0), width - 3)
                    context.fill(
                        Path(ellipseIn: CGRect(x: x, y: y, width: 3, height: 2)),
                        with: .color(Color(red: 1.0, green: 0.72, blue: 0.82).opacity(0.9))
                    )

                case .sparkles:
                    // Golden plus-sparkles rising and twinkling.
                    let risen = (seedY + tick * (0.5 + CGFloat(i % 3) * 0.2)).truncatingRemainder(dividingBy: height)
                    let y = height - risen
                    let x = min(max(seedX + wobble * 1.2, 0), width - 3)
                    let bright = (ambientTick + i) % 4 < 2
                    let gold = Color(red: 1.0, green: 0.85, blue: 0.4).opacity(bright ? 0.95 : 0.45)
                    if bright {
                        context.fill(Path(CGRect(x: x, y: y + 1, width: 3, height: 1)), with: .color(gold))
                        context.fill(Path(CGRect(x: x + 1, y: y, width: 1, height: 3)), with: .color(gold))
                    } else {
                        context.fill(Path(CGRect(x: x + 1, y: y + 1, width: 1.2, height: 1.2)), with: .color(gold))
                    }
                }
            }
        }
        .frame(width: 44, height: 28)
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

    /// The outfit's pixels in unmirrored cat-grid coordinates
    /// (x, y, color-code), drawn with the same facing mirror as the cat.
    private var accessoryCanvas: some View {
        Canvas { context, _ in
            let p: CGFloat = 1.6
            let cols = 12

            for (x, y, code) in accessoryPixels {
                let drawX = facingRight ? CGFloat(cols - 1 - x) * p : CGFloat(x) * p
                let rect = CGRect(x: drawX, y: CGFloat(y) * p, width: p, height: p)
                context.fill(Path(rect), with: .color(accessoryColor(code)))
            }
        }
        .frame(width: 20, height: 16)
    }

    private var accessoryPixels: [(Int, Int, Int)] {
        switch activeOutfit {
        case .none:
            return []

        case .christmas:
            // Floppy Santa hat: red cone, white brim and pompom.
            return [
                (3, 0, 1), (4, 0, 1), (5, 0, 3),
                (1, 1, 1), (2, 1, 1), (3, 1, 1), (4, 1, 1), (5, 1, 1),
                (0, 2, 3), (1, 2, 3), (2, 2, 3), (3, 2, 3), (4, 2, 3), (5, 2, 3),
            ]

        case .halloween:
            // Pointy witch hat bent at the tip; orange band sits in the
            // middle of the wide brim row (row 2, above the eye row).
            return [
                (5, 0, 1), (6, 0, 1),
                (3, 1, 1), (4, 1, 1), (5, 1, 1),
                (0, 2, 1), (1, 2, 1), (2, 2, 2), (3, 2, 2), (4, 2, 2), (5, 2, 1), (6, 2, 1), (7, 2, 1),
            ]

        case .party:
            // Striped cone party hat with a pompom.
            return [
                (3, 0, 3),
                (2, 1, 1), (3, 1, 1),
                (0, 2, 2), (1, 2, 1), (2, 2, 2), (3, 2, 1), (4, 2, 2), (5, 2, 2),
            ]

        case .spring:
            // Flower tucked by the left ear, with a leaf.
            return [
                (1, 0, 1),
                (0, 1, 1), (1, 1, 2), (2, 1, 1),
                (1, 2, 1), (2, 2, 3),
            ]

        case .autumn:
            // A single autumn leaf resting between the ears, stem up.
            return [
                (3, 0, 3),
                (1, 1, 1), (2, 1, 1), (3, 1, 1),
                (1, 2, 1), (2, 2, 2), (3, 2, 1),
            ]

        case .winter:
            // Knit beanie: blue dome, white band and pompom.
            return [
                (3, 0, 3),
                (1, 1, 1), (2, 1, 1), (3, 1, 1), (4, 1, 1),
                (0, 2, 3), (1, 2, 3), (2, 2, 3), (3, 2, 3), (4, 2, 3), (5, 2, 3),
            ]

        case .summer:
            // Sunglasses with a shine streak (eye sits at x=2, row 4).
            return [
                (0, 3, 1), (1, 3, 1), (2, 3, 1), (3, 3, 1), (4, 3, 1),
                (0, 4, 1), (1, 4, 3), (2, 4, 1), (3, 4, 1), (4, 4, 1),
                (0, 5, 1), (1, 5, 1), (2, 5, 1), (3, 5, 1),
            ]

        case .glasses:
            // Round specs around the eye, temple arm toward the ear.
            return [
                (1, 3, 1), (2, 3, 1), (3, 3, 1),
                (1, 4, 1), (3, 4, 1), (4, 4, 1),
                (1, 5, 1), (2, 5, 1), (3, 5, 1),
            ]
        }
    }

    private func accessoryColor(_ code: Int) -> Color {
        switch activeOutfit {
        case .christmas:
            switch code {
            case 1: return Color(red: 0.85, green: 0.18, blue: 0.22)
            default: return .white
            }
        case .halloween:
            switch code {
            case 1: return Color(red: 0.42, green: 0.28, blue: 0.85)
            case 2: return Color(red: 1.0, green: 0.55, blue: 0.15)
            default: return .black
            }
        case .party:
            switch code {
            case 1: return Color(red: 1.0, green: 0.45, blue: 0.65)
            case 2: return Color(red: 1.0, green: 0.8, blue: 0.3)
            default: return .white
            }
        case .spring:
            switch code {
            case 1: return Color(red: 1.0, green: 0.65, blue: 0.8)
            case 2: return Color(red: 1.0, green: 0.85, blue: 0.3)
            default: return Color(red: 0.4, green: 0.8, blue: 0.35)
            }
        case .autumn:
            switch code {
            case 1: return Color(red: 0.95, green: 0.55, blue: 0.2)
            case 2: return Color(red: 1.0, green: 0.7, blue: 0.25)
            default: return Color(red: 0.55, green: 0.3, blue: 0.12)
            }
        case .winter:
            switch code {
            case 1: return Color(red: 0.35, green: 0.6, blue: 1.0)
            default: return .white
            }
        case .summer:
            switch code {
            case 3: return .white
            default: return Color(white: 0.22)
            }
        case .glasses:
            return Color(white: 0.8)
        case .none:
            return .white
        }
    }

    /// Grid actually drawn: petted/dancing poses override the base action
    /// (except while sleeping or fleeing, which keep their own poses).
    private var displayGrid: [[Int]] {
        if lovedActive, action == .walking {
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

/// Mini version of the island cat used as the intelligence wing
/// indicator. While a request works it does nothing but bat its
/// yarn ball. When one finishes it celebrates briefly with hearts
/// and happy face, or curls up asleep when a request fails. Uses
/// the user's own fur color and outfit, facing the notch from
/// whichever wing it is in.
struct IntelligenceCatIndicatorView: View {
    let activity: IntelligenceWingActivity
    let facingRight: Bool
    var fur: CatFurColor = .white
    var outfit: CatOutfit = .none

    @State private var stepPhase = false

    private var isCelebrating: Bool {
        if case .finished(true) = activity { return true }
        return false
    }

    private var action: IslandCatController.Action {
        switch activity {
        case .working:
            // Busy at work: batting the yarn ball back and forth.
            return .playing
        case .finished(true):
            // The loved pose (happy face + hearts) overrides the
            // grooming grid, so the cat beams for a moment.
            return .grooming
        case .finished(false):
            // Fell asleep on the job.
            return .sleeping
        case .none:
            return .grooming
        }
    }

    /// Stable identity per phase so the stepping task restarts (and
    /// the pose swaps) exactly when the activity changes.
    private var phaseID: String {
        switch activity {
        case .working: return "working"
        case .finished(true): return "finished-success"
        case .finished(false): return "finished-failure"
        case .none: return "none"
        }
    }

    /// Batting and hopping are quicker than the slower Zzz drift of
    /// the sleeping cat.
    private var stepIntervalNanoseconds: UInt64 {
        switch activity {
        case .finished(false): return 330_000_000
        case .working, .finished(true), .none: return 180_000_000
        }
    }

    var body: some View {
        Group {
            if activity == .none {
                EmptyView()
            } else {
                PixelCatView(
                    action: action,
                    stepPhase: stepPhase,
                    facingRight: facingRight,
                    fur: fur,
                    outfit: outfit,
                    loved: isCelebrating,
                    ambientEnabled: false
                )
                // Little celebration hops while the hearts bob.
                .offset(y: isCelebrating && stepPhase ? -3 : 0)
                .animation(RafAnimation.pop, value: stepPhase)
            }
        }
        .task(id: phaseID) {
            guard activity != .none else { return }
            stepPhase = false
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: stepIntervalNanoseconds)
                guard !Task.isCancelled else { return }
                stepPhase.toggle()
            }
        }
    }
}
