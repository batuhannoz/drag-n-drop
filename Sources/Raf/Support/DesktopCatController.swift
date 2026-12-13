import AppKit
import Combine
import SwiftUI

/// The island cat's desktop twin: the same sprite, fur, outfit, and
/// animation intensity, roaming along the bottom of the screen on a
/// click-through desktop-level panel. Off by default; hidden while a
/// presentation/mirroring session is active so the cat never leaks
/// into a shared screen.
@MainActor
final class DesktopCatController: ObservableObject {
    @Published private(set) var x: CGFloat = 160
    @Published private(set) var centerInsetFromBottom: CGFloat = 90
    @Published private(set) var facingRight = true
    @Published private(set) var action: IslandCatController.Action = .walking
    @Published private(set) var stepPhase = false
    @Published private(set) var isLoved = false
    @Published private(set) var forceDance = false

    private let model: ShelfModel
    private var panel: NSPanel?
    private var timer: Timer?
    private var cancellables: Set<AnyCancellable> = []
    private var lovedTask: Task<Void, Never>?
    private var danceTask: Task<Void, Never>?

    private var isEnabled = false
    private var screenWidth: CGFloat = 0
    private var remainingInAction: TimeInterval = 8
    private var stepAccumulator: TimeInterval = 0

    init(model: ShelfModel) {
        self.model = model

        model.$desktopCatEnabled
            .sink { [weak self] enabled in
                MainActor.assumeIsolated { self?.setEnabled(enabled) }
            }
            .store(in: &cancellables)

        model.$isPresentationActive
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshVisibility() }
            }
            .store(in: &cancellables)

        // The Settings test buttons drive both cats: whatever the
        // user asks the island cat to do, the desktop cat mirrors.
        NotificationCenter.default.addObserver(
            forName: .rafTriggerIslandCat, object: nil, queue: .main
        ) { [weak self] note in
            let forcedAction = note.object as? IslandCatController.Action
            MainActor.assumeIsolated {
                self?.trigger(forcedAction)
            }
        }
        NotificationCenter.default.addObserver(
            forName: .rafTriggerIslandCatDance, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.danceForTesting() }
        }
        NotificationCenter.default.addObserver(
            forName: .rafTriggerIslandCatPet, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.pet() }
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.relayout() }
        }
    }

    // MARK: - Lifecycle

    private func setEnabled(_ enabled: Bool) {
        guard enabled != isEnabled else { return }
        isEnabled = enabled

        if enabled {
            ensurePanel()
            relayout()
            startTimer()
            refreshVisibility()
        } else {
            timer?.invalidate()
            timer = nil
            panel?.orderOut(nil)
        }
    }

    private func refreshVisibility() {
        guard isEnabled, panel != nil else { return }
        if model.isPresentationActive {
            panel?.orderOut(nil)
        } else {
            panel?.orderFrontRegardless()
        }
    }

    private func ensurePanel() {
        guard panel == nil, let screen = NSScreen.main else { return }

        let panel = NSPanel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        // Fully click-through: the pet never blocks the desktop.
        panel.ignoresMouseEvents = true
        // Just above the desktop icons, below every app window — like
        // a real desktop pet, windows naturally cover it.
        panel.level = NSWindow.Level(
            rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1
        )
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.contentView = NSHostingView(
            rootView: DesktopCatView(controller: self, model: model)
        )
        self.panel = panel
    }

    private func relayout() {
        guard let panel, let screen = NSScreen.main else { return }
        panel.setFrame(screen.frame, display: true)
        screenWidth = screen.frame.width
        // Sit just above the Dock: visibleFrame excludes it, so rest
        // the sprite's center a half-height above its top edge.
        let dockHeight = screen.visibleFrame.minY - screen.frame.minY
        centerInsetFromBottom = max(24, dockHeight) + 20
        x = min(max(x, 44), max(44, screenWidth - 44))
    }

    private func startTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    // MARK: - Behaviour

    private var intensity: CatAnimationIntensity { model.catAnimationIntensity }

    private var speedMultiplier: CGFloat {
        switch intensity {
        case .gentle: return 0.7
        case .normal: return 1
        case .lively: return 1.45
        }
    }

    private var durationMultiplier: TimeInterval {
        switch intensity {
        case .gentle: return 1.25
        case .normal: return 1
        case .lively: return 0.8
        }
    }

    private func tick() {
        guard isEnabled, screenWidth > 0 else { return }

        remainingInAction -= 1.0 / 30.0
        if remainingInAction <= 0 {
            pickNextAction()
        }

        guard action == .walking else { return }

        let speed: CGFloat = 34 * speedMultiplier
        x += speed / 30 * (facingRight ? 1 : -1)

        stepAccumulator += 1.0 / 30.0
        if stepAccumulator >= 0.22 {
            stepAccumulator = 0
            stepPhase.toggle()
        }

        if x <= 44 {
            x = 44
            facingRight = true
        } else if x >= screenWidth - 44 {
            x = screenWidth - 44
            facingRight = false
        }
    }

    private func pickNextAction() {
        // Weighted wander: mostly walking, with naps and play mixed in.
        let roll = Int.random(in: 0..<100)
        switch roll {
        case 0..<45:
            begin(.walking, seconds: 6...14)
        case 45..<55:
            begin(.eating, seconds: 5...8)
        case 55..<65:
            begin(.grooming, seconds: 5...8)
        case 65..<75:
            begin(.stretching, seconds: 3...5)
        case 75..<87:
            begin(.playing, seconds: 6...10)
        default:
            begin(.sleeping, seconds: 14...28)
        }
    }

    private func begin(_ newAction: IslandCatController.Action, seconds: ClosedRange<TimeInterval>) {
        action = newAction
        let span = seconds.upperBound - seconds.lowerBound
        remainingInAction = (seconds.lowerBound + TimeInterval.random(in: 0...span)) * durationMultiplier

        if newAction == .walking {
            // Steer away from the nearer edge, like a cat that
            // noticed the wall coming.
            if x < 180 {
                facingRight = Bool.random() ? true : Bool.random()
            } else if x > screenWidth - 180 {
                facingRight = Bool.random() ? false : Bool.random()
            } else if Bool.random() {
                facingRight.toggle()
            }
        }
    }

    /// Mirrors the island cat's Settings test actions.
    private func trigger(_ forced: IslandCatController.Action?) {
        guard isEnabled, panel != nil, !model.isPresentationActive else { return }

        switch forced {
        case .sleeping:
            begin(.sleeping, seconds: 20...30)
        case .fleeing:
            facingRight.toggle()
            begin(.walking, seconds: 6...10)
        case .walking, nil:
            begin(.walking, seconds: 8...14)
        case .eating:
            begin(.eating, seconds: 5...8)
        case .stretching:
            begin(.stretching, seconds: 3...5)
        case .playing:
            begin(.playing, seconds: 6...10)
        case .grooming:
            begin(.grooming, seconds: 5...8)
        }
    }

    private func danceForTesting() {
        guard isEnabled, panel != nil, !model.isPresentationActive else { return }
        if action == .sleeping {
            begin(.walking, seconds: 6...10)
        }
        forceDance = true
        danceTask?.cancel()
        danceTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            forceDance = false
            danceTask = nil
        }
    }

    private func pet() {
        guard isEnabled, panel != nil, !isLoved, !model.isPresentationActive else { return }
        if action == .sleeping {
            begin(.walking, seconds: 6...10)
        }
        isLoved = true
        lovedTask?.cancel()
        lovedTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            isLoved = false
            lovedTask = nil
        }
    }
}

/// Places the sprite at the controller's x along the screen's bottom
/// edge. The panel is click-through, so no hit-testing concerns.
private struct DesktopCatView: View {
    @ObservedObject var controller: DesktopCatController
    @ObservedObject var model: ShelfModel

    var body: some View {
        GeometryReader { geometry in
            PixelCatView(
                action: controller.action,
                stepPhase: controller.stepPhase,
                facingRight: controller.facingRight,
                fur: model.catFurColor,
                outfit: model.catOutfitPreference.resolvedOutfit(),
                dance: controller.forceDance,
                loved: controller.isLoved,
                ambientEnabled: model.catAmbientEnabled,
                animationIntensity: model.catAnimationIntensity
            )
            .scaleEffect(2.2)
            .position(
                x: controller.x,
                y: geometry.size.height - controller.centerInsetFromBottom
            )
        }
        .allowsHitTesting(false)
    }
}
