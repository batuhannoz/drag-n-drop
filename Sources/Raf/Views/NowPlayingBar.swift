import SwiftUI

/// Compact media bar shown inside the expanded island when Music or Spotify is active.
struct NowPlayingBar: View {
    private let mediaCornerRadius: CGFloat = 8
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

        return HStack(spacing: 11) {
            artwork(for: state, image: artImage)

            VStack(alignment: .leading, spacing: 4) {
                Text(state.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    AudioVisualizerView(
                        isAnimating: state.isPlaying && animateVisualizer,
                        tint: state.isPlaying ? .accentColor : Color.white.opacity(0.42)
                    )
                    Text(state.artist.isEmpty ? state.app.rawValue : state.artist)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.60))
                        .lineLimit(1)
                }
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
                        .font(.system(size: 10.5, weight: .heavy))
                        .foregroundStyle(Color.black.opacity(0.88))
                        .frame(width: 29, height: 29)
                        .background(Circle().fill(Color.white.opacity(0.94)))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.48), lineWidth: 1))
                        .contentShape(Circle())
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(RafPressButtonStyle(scale: 0.90))
                .animation(RafAnimation.snappy, value: state.isPlaying)
                .help(strings.playPause)

                mediaButton(systemImage: "forward.fill", help: strings.nextTrack) {
                    nowPlaying.nextTrack(for: state)
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: ShelfLayout.mediaBarHeight - 2)
        .background {
            RoundedRectangle(cornerRadius: RafRadius.card, style: .continuous)
                .fill(isSelected ? RafColor.tertiaryFill : RafColor.quaternaryFill)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func artwork(for state: NowPlayingState, image: NSImage?) -> some View {
        if let image {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: mediaCornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: mediaCornerRadius, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.24), radius: 5, y: 2)
        } else if let icon = nowPlaying.applicationIcon(for: state.app) {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 40, height: 40)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: mediaCornerRadius, style: .continuous)
                    .fill(LinearGradient.rafAccent)
                Image(systemName: "music.quarternote.3")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 40, height: 40)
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
    var tint: Color = .accentColor
    @State private var phase = false

    var body: some View {
        if isAnimating && !RafAnimation.reducesMotion {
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
                .foregroundStyle(tint)
                .frame(height: 11)
        }
    }

    private func bar(height: CGFloat, delay: Double) -> some View {
        RoundedRectangle(cornerRadius: 1, style: .continuous)
            .fill(tint)
            .frame(width: 2, height: height)
            .animation(
                .easeInOut(duration: 0.45).repeatForever(autoreverses: true).delay(delay),
                value: phase
            )
    }
}
