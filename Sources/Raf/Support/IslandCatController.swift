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
    @Published private(set) var progress: CGFloat = 0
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
    /// Continue from the edge the previous full stroll ended on.
    private var nextWalkStartsOnRight: Bool?
    private var isEnabled = true
    private var animationIntensity: CatAnimationIntensity = .normal
    private var hasWidgets = false
    private var leftHasWidgets = false
    private var rightHasWidgets = false

    func configure(
        enabled: Bool,
        leftHasWidgets: Bool,
        rightHasWidgets: Bool,
        animationIntensity: CatAnimationIntensity = .normal
    ) {
        self.isEnabled = enabled
        self.leftHasWidgets = leftHasWidgets
        self.rightHasWidgets = rightHasWidgets
        self.animationIntensity = animationIntensity
        self.hasWidgets = leftHasWidgets || rightHasWidgets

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
        if forcedAction == .sleeping {
            startNapOnWing()
        } else {
            startWalk(forcedAction: forcedAction)
        }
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
        isLoved = false
    }

    /// The user petted the cat: show hearts, a happy face, and a meow
    /// notification. The underlying walk continues uninterrupted — except
    /// when the cat is asleep: a sleeping cat that's tapped either
    /// angrily runs off to the other wing or affectionately walks away
    /// with hearts overhead. Either way it does not go back to sleep.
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
            isLoved = false
            lovedTask = nil
        }
        postMeowNotification()
    }

    /// The loved variant of the sleeping tap: hearts overhead and a happy
    /// face while it walks off the nearest edge, gone for good (no
    /// returning to the nap).
    private func leaveLoved() {
        walkTask?.cancel()
        lastAppearance = Date()
        heartBurstID += 1
        isLoved = true
        postMeowNotification()

        lovedTask?.cancel()
        lovedTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            guard !Task.isCancelled else { return }
            isLoved = false
            lovedTask = nil
        }

        let start = progress
        let target: CGFloat = progress <= 0.5 ? 0.0 : 1.0
        facingRight = target > start
        action = .walking

        walkTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let steps = max(12, Int(abs(target - start) * 48))
            for step in 0...steps {
                if Task.isCancelled { return }
                let t = CGFloat(step) / CGFloat(steps)
                progress = start + (target - start) * t
                stepPhase.toggle()
                try? await Task.sleep(nanoseconds: 110_000_000)
            }
            guard !Task.isCancelled else { return }
            isVisible = false
            isLoved = false
            walkTask = nil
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
    /// stretches briefly, then wanders off.
    func wakeUp() {
        guard isVisible, action == .sleeping else { return }
        walkTask?.cancel()
        action = .stretching
        lastAppearance = Date()

        walkTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else { return }
            isVisible = false
            walkTask = nil
        }
    }

    /// When music starts while the cat sleeps, it stretches, then calmly
    /// wanders to the other wing and starts bobbing along with the music.
    func fleeToOtherWing() {
        // Also accept .stretching: wakeUp() may run first on the same icon
        // change and start the wake stretch — the angry run overrides it.
        guard isVisible, action == .sleeping || action == .stretching else { return }
        walkTask?.cancel()
        lovedTask?.cancel()
        lovedTask = nil
        isLoved = false
        lastAppearance = Date()

        let start = progress
        let target: CGFloat = progress <= 0.5 ? 1.0 : 0.0
        facingRight = target > start
        action = .stretching

        walkTask = Task { @MainActor [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard !Task.isCancelled else { return }
            action = .walking
            let steps = 28
            for step in 0...steps {
                if Task.isCancelled { return }
                let t = CGFloat(step) / CGFloat(steps)
                progress = start + (target - start) * t
                stepPhase.toggle()
                try? await Task.sleep(nanoseconds: animationIntensity.effectiveMovementIntervalNanoseconds)
            }
            guard !Task.isCancelled else { return }
            isVisible = false
            walkTask = nil
        }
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

    private func checkSchedule() {
        guard isEnabled, !isVisible else { return }
        // Let the island breathe between visits: ten minutes without widgets,
        // twenty when the wings already have activity.
        let baseInterval: TimeInterval = hasWidgets ? 1_200 : 600
        let interval = baseInterval * animationIntensity.appearanceIntervalMultiplier
        if Date().timeIntervalSince(lastAppearance) >= interval {
            startWalk()
        }
    }

    private func startNapOnWing() {
        walkTask?.cancel()
        lastAppearance = Date()

        // If one wing has icons and the other is empty, walk from the
        // occupied wing across the notch into the empty wing and nap there.
        if leftHasWidgets != rightHasWidgets {
            let walkRight = leftHasWidgets
            facingRight = walkRight
            progress = walkRight ? 0.25 : 0.75
            let targetProgress: CGFloat = walkRight ? 0.75 : 0.25
            action = .walking
            isVisible = true

            walkTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let walkSteps = 22
                let start = progress
                for step in 0...walkSteps {
                    if Task.isCancelled { return }
                    let t = CGFloat(step) / CGFloat(walkSteps)
                    progress = start + (targetProgress - start) * t
                    stepPhase.toggle()
                    try? await Task.sleep(nanoseconds: animationIntensity.effectiveMovementIntervalNanoseconds)
                }

                action = .sleeping
                await sleepLoop()
            }
            return
        }

        facingRight = Bool.random()
        // Sit centered in the left (0.25) or right (0.75) wing.
        progress = facingRight ? 0.25 : 0.75
        action = .sleeping
        isVisible = true

        walkTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await sleepLoop()
        }
    }

    private func startWalk(forcedAction: Action? = nil) {
        walkTask?.cancel()
        lastAppearance = Date()
        let startsOnRight = nextWalkStartsOnRight ?? Bool.random()
        facingRight = !startsOnRight
        progress = startsOnRight ? 1.0 : 0.0
        action = .walking
        isVisible = true

        let pauseAction: Action? =
            forcedAction == .walking
            ? nil
            : (forcedAction
                ?? ([.eating, .sleeping, .stretching, .playing, .grooming].randomElement() ?? .eating))
        // Pause in the middle of one of the two wings (0.25 or 0.75), never
        // behind the notch. When exactly one wing holds icons, pause in the
        // empty wing so the cat never sits on top of an existing icon.
        let pauseProgress: CGFloat =
            leftHasWidgets != rightHasWidgets
            ? (leftHasWidgets ? 0.75 : 0.25)
            : (Bool.random() ? 0.25 : 0.75)
        let pauseAt: CGFloat = facingRight ? pauseProgress : 1 - pauseProgress

        walkTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let totalSteps = 44
            var didPause = false

            for step in 0...totalSteps {
                if Task.isCancelled { return }

                let t = CGFloat(step) / CGFloat(totalSteps)
                let current = facingRight ? t : (1.0 - t)
                progress = current
                stepPhase.toggle()

                if let pauseAction, !didPause, t >= pauseAt {
                    didPause = true
                    action = pauseAction
                    if pauseAction == .sleeping {
                        // Fall asleep here and stay asleep until a new icon
                        // appears (wakeUp); the walk does not resume.
                        await sleepLoop()
                        return
                    }
                    // Vary each stop so the cat does not repeat the same mechanical beat.
                    let pauseSteps = Int.random(in: 16...27)
                    for _ in 0..<pauseSteps {
                        if Task.isCancelled { return }
                        stepPhase.toggle()
                        try? await Task.sleep(nanoseconds: animationIntensity.effectiveMovementIntervalNanoseconds)
                    }
                    action = .walking
                }

                try? await Task.sleep(nanoseconds: animationIntensity.effectiveMovementIntervalNanoseconds)
            }

            nextWalkStartsOnRight = !startsOnRight
            isVisible = false
            walkTask = nil
        }
    }
}
