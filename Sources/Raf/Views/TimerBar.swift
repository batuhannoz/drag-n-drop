import SwiftUI

/// Compact countdown bar shown only while a timer is active.
struct TimerBar: View {
    @ObservedObject var timer: ShelfTimerController
    let strings: AppStrings
    let onResetTimer: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "timer")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors:
                                    timer.isRunning
                                    ? [Color.orange, Color.orange.opacity(0.6)]
                                    : [
                                        Color.white.opacity(0.16),
                                        Color.white.opacity(0.08),
                                    ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
                .overlay {
                    Circle()
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                }
                .animation(RafAnimation.snappy, value: timer.isRunning)

            Text(timer.formattedRemaining)
                .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .contentTransition(.numericText())
                .animation(RafAnimation.snappy, value: timer.formattedRemaining)

            if timer.isPomodoro {
                Text(
                    timer.phase == .focus
                        ? strings.pomodoroFocus
                        : strings.pomodoroBreak
                )
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.orange)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.orange.opacity(0.16)))
                .overlay {
                    Capsule()
                        .strokeBorder(Color.orange.opacity(0.30), lineWidth: 1)
                }

                Text(strings.pomodoroRoundText(timer.pomodoroRound))
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.45))
            } else {
                Text(strings.timerTitle)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.45))
            }

            Spacer(minLength: 4)

            RafIconButton(
                systemImage: timer.isRunning ? "pause.fill" : "play.fill",
                size: 24,
                iconSize: 10.5,
                help: timer.isRunning ? strings.pauseTimer : strings.resumeTimer
            ) {
                timer.togglePause()
            }

            RafIconButton(
                systemImage: "xmark",
                size: 24,
                iconSize: 10,
                tint: Color.white.opacity(0.75),
                help: strings.resetTimer
            ) {
                // No animation: the controller resizes the panel
                // synchronously in this same turn, so the bar must
                // disappear in place instead of sliding.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    onResetTimer()
                }
            }
        }
        .padding(.horizontal, 11)
        .frame(height: ShelfLayout.timerBarHeight - 4)
        .background {
            RoundedRectangle(cornerRadius: RafRadius.card, style: .continuous)
                .fill(Color.black.opacity(0.26))
                .overlay {
                    if #available(macOS 26.0, *) {
                        RoundedRectangle(cornerRadius: RafRadius.card, style: .continuous)
                            .fill(.clear)
                            .glassEffect(
                                .regular.tint(Color.orange.opacity(0.10)),
                                in: RoundedRectangle(cornerRadius: RafRadius.card, style: .continuous)
                            )
                    }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: RafRadius.card, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                }
        }
        .overlay(alignment: .bottom) {
            GeometryReader { geometry in
                let progress = timer.totalSeconds > 0
                    ? 1 - CGFloat(timer.remainingSeconds) / CGFloat(timer.totalSeconds)
                    : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule()
                        .fill(timer.isPomodoro ? Color.orange : Color.accentColor)
                        .frame(width: max(3, geometry.size.width * progress))
                }
                .frame(height: 2)
            }
            .frame(height: 2)
            .padding(.horizontal, 12)
            .padding(.bottom, 2)
        }
        .padding(.horizontal, 4)
    }
}
