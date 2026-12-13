import SwiftUI

/// Compact media bar shown inside the expanded island when Music or Spotify is active.
struct NowPlayingBar: View {
    @ObservedObject var nowPlaying: NowPlayingController
    let strings: AppStrings
    var animateVisualizer: Bool = true

    var body: some View {
        if !nowPlaying.items.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(nowPlaying.items.enumerated()), id: \.offset) { index, item in
                    row(for: item, isSelected: index == nowPlaying.selectedIndex)
                }
            }
        }
    }

    private func row(for item: NowPlayingItem, isSelected: Bool) -> some View {
        let state = item.state
        let artImage =
            item.artworkData.flatMap { NSImage(data: $0) }
            ?? (isSelected ? nowPlaying.artworkImage : nil)

        return HStack(spacing: 9) {
            artwork(for: state, image: artImage)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(state.title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if state.isPlaying {
                        AudioVisualizerView(isAnimating: animateVisualizer)
                    }
                }

                Text(state.artist)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                mediaButton(systemImage: "backward.fill", help: strings.previousTrack) {
                    nowPlaying.previousTrack(for: state)
                }
                Button {
                    nowPlaying.togglePlayPause(for: state)
                } label: {
                    Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(LinearGradient.rafAccent))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.20), lineWidth: 1))
                        .shadow(color: Color.accentColor.opacity(0.35), radius: 6, y: 2)
                        .contentShape(Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(RafPressButtonStyle(scale: 0.90))
                .animation(RafAnimation.pop, value: state.isPlaying)
                .help(strings.playPause)

                mediaButton(systemImage: "forward.fill", help: strings.nextTrack) {
                    nowPlaying.nextTrack(for: state)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: ShelfLayout.mediaBarHeight)
        .background {
            RoundedRectangle(cornerRadius: RafRadius.card, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: isSelected
                            ? [
                                Color.white.opacity(0.10),
                                Color.white.opacity(0.045),
                            ]
                            : [
                                Color.white.opacity(0.055),
                                Color.white.opacity(0.02),
                            ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .padding(.horizontal, 4)
                .padding(.vertical, 3)
        }
        .overlay {
            RoundedRectangle(cornerRadius: RafRadius.card, style: .continuous)
                .strokeBorder(
                    Color.white.opacity(isSelected ? 0.12 : 0.06),
                    lineWidth: 1
                )
                .padding(.horizontal, 4)
                .padding(.vertical, 3)
        }
    }

    @ViewBuilder
    private func artwork(for state: NowPlayingState, image: NSImage?) -> some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
        } else if let icon = nowPlaying.applicationIcon(for: state.app) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 30, height: 30)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient.rafAccent)
                Image(systemName: "music.quarternote.3")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 32, height: 32)
        }
    }

    private func mediaButton(
        systemImage: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        RafIconButton(systemImage: systemImage, size: 24, iconSize: 11, help: help) {
            action()
        }
    }
}

/// Animated 3-bar mini audio equalizer, or a static music icon when animation is disabled.
struct AudioVisualizerView: View {
    var isAnimating: Bool = true
    @State private var phase = false

    var body: some View {
        if isAnimating {
            HStack(alignment: .bottom, spacing: 1.5) {
                bar(height: phase ? 10 : 4, delay: 0)
                bar(height: phase ? 5 : 11, delay: 0.12)
                bar(height: phase ? 9 : 5, delay: 0.24)
            }
            .frame(height: 11)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) {
                    phase = true
                }
            }
        } else {
            Image(systemName: "music.note")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(height: 11)
        }
    }

    private func bar(height: CGFloat, delay: Double) -> some View {
        RoundedRectangle(cornerRadius: 1, style: .continuous)
            .fill(Color.accentColor)
            .frame(width: 2, height: height)
            .animation(
                .easeInOut(duration: 0.45).repeatForever(autoreverses: true).delay(delay),
                value: phase
            )
    }
}
