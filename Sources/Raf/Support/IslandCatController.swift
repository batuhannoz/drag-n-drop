import Combine
import Foundation
import SwiftUI
import UserNotifications

extension Notification.Name {
    static let rafTriggerIslandCat = Notification.Name("RafTriggerIslandCat")
    static let rafIslandCatVisibilityChanged = Notification.Name("RafIslandCatVisibilityChanged")
    /// Settings test buttons for the newer cat features.
    static let rafTriggerIslandCatDance = Notification.Name("RafTriggerIslandCatDance")
    static let rafTriggerIslandCatPet = Notification.Name("RafTriggerIslandCatPet")
}

/// Cute closed-island cat mascot that occasionally strolls across the
/// island, pauses to eat, nap, or stretch, and wanders off.
@MainActor
final class IslandCatController: ObservableObject {
    enum Action: CaseIterable, Sendable {
        case walking
        case eating
        case sleeping
        case stretching
        case playing
        case grooming
        /// Angry run to the other wing (triggered when music starts
        /// while the cat is asleep).
        case fleeing
    }

    @Published private(set) var isVisible = false {
        didSet {
            if oldValue != isVisible {
                NotificationCenter.default.post(
                    name: .rafIslandCatVisibilityChanged,
                    object: isVisible
                )
            }
        }
    }
    /// Which side of the notch the cat is on: -1 left, 1 right.
    @Published private(set) var side: CGFloat = -1
    /// 0 = hidden behind the notch, 1 = out in its lane.
    @Published private(set) var depth: CGFloat = 0
    /// Duration of the walk that `depth` is currently animating through.
    @Published private(set) var travelDuration: TimeInterval = 1
    @Published private(set) var isMoving = false
    @Published private(set) var facingRight = true
    @Published private(set) var action: Action = .walking
    @Published private(set) var stepPhase = false
    /// Incremented on every pet so the view can restart the hearts burst.
    @Published private(set) var heartBurstID = 0
    /// True briefly after the cat is petted (happy face + floating hearts).
    @Published private(set) var isLoved = false
    /// Test override (Settings "Dance" button): pretend music is playing
    /// so the cat bobs along even when nothing is actually playing.
    @Published private(set) var forceDance = false

    private var danceTask: Task<Void, Never>?
    private var lovedTask: Task<Void, Never>?
    private var scheduleTimer: Timer?
    private var walkTask: Task<Void, Never>?
    private var lastAppearance = Date.distantPast
    private var nextSide: CGFloat = Bool.random() ? 1 : -1
    private var isEnabled = true
    private var animationIntensity: CatAnimationIntensity = .normal
    private var hasWidgets = false

    /// Time the wings need to open before the cat steps out.
    private static let wingOpenSeconds: TimeInterval = 0.35

    func configure(
        enabled: Bool,
        hasWidgets: Bool,
        animationIntensity: CatAnimationIntensity = .normal
    ) {
        self.isEnabled = enabled
        self.hasWidgets = hasWidgets
        self.animationIntensity = animationIntensity

        if !enabled {
            stop()
            return
        }

        if scheduleTimer == nil {
            scheduleTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.checkSchedule()
                }
            }
        }
    }

    /// Immediately sends the cat out for a stroll or specific action (used by Settings test buttons).
    func triggerNow(action forcedAction: Action? = nil) {
        guard isEnabled else { return }
        startStroll(forcedAction: forcedAction)
    }

    /// Summons the cat and makes it dance for a few seconds (test button).
    func danceForTesting() {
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

    func stop() {
        walkTask?.cancel()
        walkTask = nil
        lovedTask?.cancel()
        lovedTask = nil
        danceTask?.cancel()
        danceTask = nil
        forceDance = false
        scheduleTimer?.invalidate()
        scheduleTimer = nil
        isVisible = false
        isMoving = false
        isLoved = false
        depth = 0
    }

    /// The user petted the cat: show hearts, a happy face, and a meow
    /// notification. The stroll continues — except when the cat is asleep:
    /// then it either moves to the other side or leaves with hearts.
    func pet() {
        guard isVisible, action != .fleeing else { return }

        if action == .sleeping {
            if Bool.random() {
                fleeToOtherWing()
            } else {
                leaveLoved()
            }
            return
        }
        showLove()
        postMeowNotification()
    }

    private func showLove() {
        heartBurstID += 1
        isLoved = true
        lovedTask?.cancel()
        lovedTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for _ in 0..<7 {
                if Task.isCancelled { return }
                stepPhase.toggle()
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            guard !Task.isCancelled else { return }
            isLoved = false
            lovedTask = nil
        }
    }

    private func leaveLoved() {
        showLove()
        postMeowNotification()
        run { cat in
            guard await cat.travel(to: 0) else { return }
            cat.leave()
        }
    }

    private func postMeowNotification() {
        let content = UNMutableNotificationContent()
        content.title = "Miyav! 🐾"
        content.body = "Meow! Thanks for the pets. / Sevdiğin için mır mır."
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "raf-cat-meow-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    /// Wakes a sleeping cat (a new closed-island icon appeared). The cat
    /// stretches briefly, then walks back behind the notch.
    func wakeUp() {
        guard isVisible, action == .sleeping else { return }
        action = .stretching
        run { cat in
            guard await cat.hold(0.9), await cat.travel(to: 0) else { return }
            cat.leave()
        }
    }

    /// When music starts while the cat sleeps, it stretches, slips behind
    /// the notch to the other side and bobs along for a moment.
    func fleeToOtherWing() {
        // Also accept .stretching: wakeUp() may run first on the same icon
        // change and start the wake stretch — this overrides it.
        guard isVisible, action == .sleeping || action == .stretching else { return }
        lovedTask?.cancel()
        lovedTask = nil
        isLoved = false
        action = .stretching

        run { cat in
            guard await cat.hold(0.65), await cat.travel(to: 0) else { return }
            cat.side = -cat.side
            guard await cat.hold(0.4), await cat.travel(to: 1) else { return }
            cat.action = .grooming
            guard await cat.hold(3), await cat.travel(to: 0) else { return }
            cat.leave()
        }
    }

    private func checkSchedule() {
        guard isEnabled, !isVisible else { return }
        // Let the island breathe between visits: ten minutes without widgets,
        // twenty when the wings already have activity.
        let baseInterval: TimeInterval = hasWidgets ? 1_200 : 600
        let interval = baseInterval * animationIntensity.appearanceIntervalMultiplier
        if Date().timeIntervalSince(lastAppearance) >= interval {
            startStroll()
        }
    }

    /// Out on one side, do something, slip behind the notch, peek out on
    /// the other side, and go home.
    private func startStroll(forcedAction: Action? = nil) {
        let pauseAction: Action? =
            forcedAction == .walking
            ? nil
            : (forcedAction
                ?? [.eating, .sleeping, .stretching, .playing, .grooming].randomElement())

        if !isVisible {
            side = nextSide
            nextSide = -side
            depth = 0
            facingRight = side > 0
        }
        action = .walking
        isLoved = false
        isVisible = true

        run { cat in
            guard await cat.hold(Self.wingOpenSeconds), await cat.travel(to: 1) else { return }
            if let pauseAction {
                cat.action = pauseAction
                if pauseAction == .sleeping {
                    // Stays asleep until woken or petted.
                    await cat.sleepLoop()
                    return
                }
                guard await cat.hold(Double.random(in: 3...4.5), stepping: true) else { return }
            }
            guard await cat.travel(to: 0) else { return }
            cat.side = -cat.side
            guard await cat.hold(0.5), await cat.travel(to: 1) else { return }
            cat.action = .grooming
            guard await cat.hold(1.6, stepping: true), await cat.travel(to: 0) else { return }
            cat.leave()
        }
    }

    private func run(_ script: @escaping @MainActor (IslandCatController) async -> Void) {
        walkTask?.cancel()
        isMoving = false
        lastAppearance = Date()
        walkTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await script(self)
        }
    }

    private func leave() {
        isVisible = false
        isLoved = false
        walkTask = nil
    }

    /// Walks to `target` depth; returns false if the walk was cancelled.
    private func travel(to target: CGFloat) async -> Bool {
        let interval = animationIntensity.effectiveMovementIntervalNanoseconds
        let seconds = Double(interval) * 8 / 1_000_000_000 * Double(abs(target - depth))
        facingRight = (target > depth) == (side > 0)
        action = .walking
        travelDuration = seconds
        isMoving = true
        depth = target
        let finished = await hold(seconds, stepping: true)
        if finished { isMoving = false }
        return finished
    }

    /// Waits, optionally advancing animation frames; false when cancelled.
    private func hold(_ seconds: TimeInterval, stepping: Bool = false) async -> Bool {
        let interval = animationIntensity.effectiveMovementIntervalNanoseconds
        var remaining = UInt64(max(0, seconds) * 1_000_000_000)
        while remaining > 0 {
            let slice = stepping ? min(interval, remaining) : remaining
            try? await Task.sleep(nanoseconds: slice)
            if Task.isCancelled { return false }
            if stepping { stepPhase.toggle() }
            remaining -= slice
        }
        return true
    }

    /// Once asleep, the cat stays asleep (animated zZ) until `wakeUp()`
    /// cancels this loop — e.g. when a new icon appears in a wing.
    private func sleepLoop() async {
        while !Task.isCancelled {
            stepPhase.toggle()
            let interval: UInt64 =
                switch animationIntensity {
                case .gentle: 1_000_000_000
                case .normal: 760_000_000
                case .lively: 500_000_000
                }
            let powerScale = ProcessInfo.processInfo.isLowPowerModeEnabled ? 1.75 : 1.0
            try? await Task.sleep(nanoseconds: UInt64(Double(interval) * powerScale))
        }
    }
}
