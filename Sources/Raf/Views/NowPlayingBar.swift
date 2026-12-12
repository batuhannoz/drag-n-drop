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

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(state.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    if state.isPlaying {
                        AudioVisualizerView(isAnimating: animateVisualizer)
                    }
                }

                Text(state.artist)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            HStack(spacing: 2) {
                mediaButton(systemImage: "backward.fill", help: strings.previousTrack) {
                    nowPlaying.previousTrack(for: state)
                }
                Button {
                    nowPlaying.togglePlayPause(for: state)
                } label: {
                    Image(systemName: state.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 24, height: 24)
                        .contentShape(Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
                .animation(.spring(response: 0.28, dampingFraction: 0.72), value: state.isPlaying)
                .help(strings.playPause)

                mediaButton(systemImage: "forward.fill", help: strings.nextTrack) {
                    nowPlaying.nextTrack(for: state)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: ShelfLayout.mediaBarHeight)
    }

    @ViewBuilder
    private func artwork(for state: NowPlayingState, image: NSImage?) -> some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 30, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else if let icon = nowPlaying.applicationIcon(for: state.app) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 30, height: 30)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.white.opacity(0.1))
                Image(systemName: "music.quarternote.3")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .frame(width: 30, height: 30)
        }
    }

    private func mediaButton(
        systemImage: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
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
