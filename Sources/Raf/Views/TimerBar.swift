import SwiftUI

/// Quick Pomodoro / countdown timer bar inside the expanded island.
struct TimerBar: View {
    @ObservedObject var timer: ShelfTimerController
    let strings: AppStrings
    let onResetTimer: () -> Void

    private let presets = [5, 15, 25, 45]

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "timer")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(timer.isRunning ? Color.orange : Color.white.opacity(0.6))

            if timer.isActive {
                Text(timer.formattedRemaining)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)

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
            } else {
                Text(strings.timerTitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.65))

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    ForEach(presets, id: \.self) { minutes in
                        Button {
                            timer.start(minutes: minutes)
                        } label: {
                            Text("\(minutes)m")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: ShelfLayout.timerBarHeight)
    }
}
