import AppKit
import Combine
import Foundation

/// Quick Pomodoro / countdown timer that can also display in the collapsed notch wings.
@MainActor
final class ShelfTimerController: ObservableObject {
    @Published private(set) var remainingSeconds: Int = 0
    @Published private(set) var totalSeconds: Int = 0
    @Published private(set) var isRunning = false

    var onFinish: (() -> Void)?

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
        let seconds = max(1, minutes * 60)
        totalSeconds = seconds
        remainingSeconds = seconds
        isRunning = true
        scheduleTimer()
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

        if remainingSeconds == 0 {
            isRunning = false
            timer?.invalidate()
            timer = nil
            NSSound(named: "Glass")?.play()
            onFinish?()
        }
    }
}
