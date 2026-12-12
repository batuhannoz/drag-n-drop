import SwiftUI

/// Compact countdown bar shown only while a timer is active.
struct TimerBar: View {
    @ObservedObject var timer: ShelfTimerController
    let strings: AppStrings
    let onResetTimer: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "timer")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(timer.isRunning ? Color.orange : Color.white.opacity(0.6))

            Text(timer.formattedRemaining)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)

            if timer.isPomodoro {
                Text(
                    timer.phase == .focus
                        ? strings.pomodoroFocus
                        : strings.pomodoroBreak
                )
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.orange.opacity(0.85))

                Text(strings.pomodoroRoundText(timer.pomodoroRound))
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.4))
            } else {
                Text(strings.timerTitle)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.4))
            }

            Spacer(minLength: 4)

            Button {
                timer.togglePause()
            } label: {
                Image(systemName: timer.isRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.plain)
            .help(timer.isRunning ? strings.pauseTimer : strings.resumeTimer)

            Button {
                // No animation: the controller resizes the panel
                // synchronously in this same turn, so the bar must
                // disappear in place instead of sliding.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    onResetTimer()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .frame(width: 24, height: 24)
                    .background(Color.white.opacity(0.08), in: Circle())
            }
            .buttonStyle(.plain)
            .help(strings.resetTimer)
        }
        .padding(.horizontal, 12)
        .frame(height: ShelfLayout.timerBarHeight)
    }
}
