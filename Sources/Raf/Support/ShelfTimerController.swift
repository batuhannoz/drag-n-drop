import AppKit
import Combine
import Foundation

/// Quick Pomodoro / countdown timer that can also display in the collapsed notch wings.
@MainActor
final class ShelfTimerController: ObservableObject {
    /// Which kind of countdown is running.
    enum Phase: Equatable, Sendable {
        case countdown
        case focus
        case breakTime
    }

    static let pomodoroFocusMinutes = 25
    static let pomodoroBreakMinutes = 5

    @Published private(set) var remainingSeconds: Int = 0
    @Published private(set) var totalSeconds: Int = 0
    @Published private(set) var isRunning = false
    @Published private(set) var phase: Phase = .countdown
    @Published private(set) var completedFocusRounds = 0

    var onFinish: (() -> Void)?
    /// Called when a Pomodoro phase ends and the next one begins.
    var onPomodoroPhaseChange: ((Phase, Int) -> Void)?

    var isPomodoro: Bool { phase != .countdown }

    /// 1-based current Pomodoro round, for display.
    var pomodoroRound: Int { completedFocusRounds + 1 }

    private var timer: Timer?

    var isActive: Bool {
        remainingSeconds > 0
    }

    var formattedRemaining: String {
        Self.format(seconds: remainingSeconds)
    }

    nonisolated static func format(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let mins = clamped / 60
        let secs = clamped % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    func start(minutes: Int) {
        phase = .countdown
        completedFocusRounds = 0
        let seconds = max(1, minutes * 60)
        totalSeconds = seconds
        remainingSeconds = seconds
        isRunning = true
        scheduleTimer()
    }

    /// Starts a Pomodoro cycle: 25 minutes focus, then 5 minutes break,
    /// repeating until reset.
    func startPomodoro() {
        phase = .focus
        completedFocusRounds = 0
        totalSeconds = Self.pomodoroFocusMinutes * 60
        remainingSeconds = totalSeconds
        isRunning = true
        scheduleTimer()
    }

    /// The phase that follows a finished Pomodoro phase.
    static func nextPhase(after phase: Phase) -> Phase {
        switch phase {
        case .focus: return .breakTime
        case .breakTime: return .focus
        case .countdown: return .countdown
        }
    }

    static func durationSeconds(for phase: Phase) -> Int {
        switch phase {
        case .focus: return pomodoroFocusMinutes * 60
        case .breakTime: return pomodoroBreakMinutes * 60
        case .countdown: return 0
        }
    }

    func togglePause() {
        guard remainingSeconds > 0 else { return }
        if isRunning {
            isRunning = false
            timer?.invalidate()
            timer = nil
        } else {
            isRunning = true
            scheduleTimer()
        }
    }

    func reset() {
        timer?.invalidate()
        timer = nil
        isRunning = false
        remainingSeconds = 0
        totalSeconds = 0
        phase = .countdown
        completedFocusRounds = 0
    }

    private func scheduleTimer() {
        timer?.invalidate()
        let newTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }

    private func tick() {
        guard isRunning, remainingSeconds > 0 else { return }
        remainingSeconds -= 1

        guard remainingSeconds == 0 else { return }

        NSSound(named: "Glass")?.play()

        if isPomodoro {
            if phase == .focus { completedFocusRounds += 1 }
            phase = Self.nextPhase(after: phase)
            totalSeconds = Self.durationSeconds(for: phase)
            remainingSeconds = totalSeconds
            // `isRunning` stays true and the timer stays scheduled:
            // the next phase starts immediately.
            onPomodoroPhaseChange?(phase, completedFocusRounds)
        } else {
            isRunning = false
            timer?.invalidate()
            timer = nil
            onFinish?()
        }
    }
}
