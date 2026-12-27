import AppKit
import SwiftUI

/// Horizontal, scrollable view of the most recent clipboard items.
struct ClipboardHistoryBar: View {
    @ObservedObject var history: ClipboardHistoryController
    let strings: AppStrings
    let onCopy: (ClipboardEntry) -> Void
    let onRemove: (ClipboardEntry) -> Void
    let onClear: () -> Void
    let onTogglePin: (ClipboardEntry) -> Void
    let onRecognizeText: (ClipboardEntry) -> Void
    let onSummarize: (ClipboardEntry) -> Void

    @State private var hoveredID: ClipboardEntry.ID?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if !history.entries.isEmpty {
                    Text("\(history.entries.count) " + (strings.language == .turkish ? "kayıt" : "items"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(RafColor.secondaryLabel)
                        .contentTransition(.numericText())
                        .animation(RafAnimation.snappy, value: history.entries.count)
                }

                Spacer(minLength: 4)

                if !history.entries.isEmpty {
                    Button(strings.clipboardHistoryClear) {
                        onClear()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(RafColor.secondaryLabel)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .frame(height: 28, alignment: .bottom)

            if history.entries.isEmpty {
                Text(strings.clipboardHistoryEmpty)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.38))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 2) {
                        ForEach(history.entries) { entry in
                            card(for: entry)
                        }
                    }
                    .padding(6)
                }
                // Keep rows inside the rounded surface.
                .clipShape(RoundedRectangle(cornerRadius: RafRadius.row, style: .continuous))
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
            }
        }
        .frame(height: ShelfLayout.clipboardBarHeight)
    }

    private func card(for entry: ClipboardEntry) -> some View {
        Button {
            onCopy(entry)
        } label: {
            HStack(spacing: 7) {
                preview(for: entry)

                VStack(alignment: .leading, spacing: 2) {
                    Text(displayTitle(for: entry))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(displaySubtitle(for: entry))
                        .font(.system(size: 10))
                        .foregroundStyle(Color.white.opacity(0.42))
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 44)
            .frame(maxWidth: .infinity)
            .background {
                RoundedRectangle(cornerRadius: RafRadius.row, style: .continuous)
                    .fill(hoveredID == entry.id ? RafColor.tertiaryFill : .clear)
            }
            .contentShape(RoundedRectangle(cornerRadius: RafRadius.row, style: .continuous))
        }
        .buttonStyle(RafPressButtonStyle(scale: 0.96))
        .help(entry.title)
        .onHover { hoveredID = $0 ? entry.id : (hoveredID == entry.id ? nil : hoveredID) }
        .contextMenu {
            Button(strings.copy) { onCopy(entry) }
            Button(entry.isPinned ? strings.unpinFromHistory : strings.pinToHistory) {
                onTogglePin(entry)
            }
            if entry.kind == .image {
                Button(strings.copyTextFromImage) { onRecognizeText(entry) }
            }
            if entry.kind == .text, AppleIntelligence.isAvailable {
                Button(strings.summarizeWithIntelligence) { onSummarize(entry) }
            }
            Button(strings.removeFromHistory, role: .destructive) { onRemove(entry) }
        }
        .overlay(alignment: .topTrailing) {
            if entry.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .offset(x: -8, y: 8)
            }
        }
    }

    @ViewBuilder
    private func preview(for entry: ClipboardEntry) -> some View {
        switch entry.kind {
        case .image:
            if let filename = entry.imageFilename,
                let image = NSImage(contentsOf: clipboardImageURL(filename))
            {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            } else {
                placeholder(symbol: "photo")
            }
        case .files:
            if let first = entry.filePaths.first {
                Image(nsImage: NSWorkspace.shared.icon(forFile: first))
                    .resizable()
                    .frame(width: 30, height: 30)
            } else {
                placeholder(symbol: "doc")
            }
        case .text:
            placeholder(symbol: "text.alignleft")
        }
    }

    private func placeholder(symbol: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.accentColor.opacity(0.22),
                            Color.accentColor.opacity(0.08),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.accentColor)
        }
        .frame(width: 32, height: 32)
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        }
    }

    private func displayTitle(for entry: ClipboardEntry) -> String {
        switch entry.kind {
        case .image: return strings.imageLabel
        case .files: return entry.title
        case .text: return entry.title
        }
    }

    private func displaySubtitle(for entry: ClipboardEntry) -> String {
        switch entry.kind {
        case .files:
            return entry.filePaths.count == 1
                ? strings.fileLabel
                : strings.fileCountText(entry.filePaths.count)
        case .image, .text:
            return entry.subtitle
        }
    }

    private func clipboardImageURL(_ filename: String) -> URL {
        let appSupport =
            FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? FileManager.default.temporaryDirectory
        return
            appSupport
            .appendingPathComponent("Raf/Clipboard", isDirectory: true)
            .appendingPathComponent(filename)
    }
}
