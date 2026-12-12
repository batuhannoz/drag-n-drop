import AppKit
import SwiftUI

/// A single file row with hover-only quick actions.
struct ShelfItemRow: View {
    let item: ShelfItem
    let strings: AppStrings
    let onOpen: () -> Void
    let onCopy: () -> Void
    let onCut: () -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void

    @State private var isHovered = false
    @State private var didCopy = false
    @State private var copyFeedbackTask: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: item.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(item.detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            actions
                .opacity(isHovered ? 1 : 0)
                .allowsHitTesting(isHovered)
        }
        .padding(.leading, 8)
        .padding(.trailing, 6)
        .frame(height: ShelfLayout.rowHeight)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(isHovered ? 0.08 : 0))
        }
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .onTapGesture(count: 2, perform: onOpen)
        .onDrag {
            NSItemProvider(contentsOf: item.url)
                ?? NSItemProvider(object: item.url as NSURL)
        }
        .contextMenu {
            Button(strings.open) { onOpen() }
            Button(strings.revealInFinder) { onReveal() }

            Divider()

            Button(strings.copy) { onCopy() }
            Button(strings.cut) { onCut() }

            Divider()

            Button(strings.removeFromShelf, role: .destructive) { onRemove() }
        }
        .help(item.url.path)
        .onDisappear {
            copyFeedbackTask?.cancel()
        }
    }

    private var actions: some View {
        HStack(spacing: 1) {
            RowActionButton(
                systemImage: didCopy ? "checkmark" : "doc.on.doc",
                title: didCopy ? strings.copied : strings.copy,
                tint: didCopy ? Color(nsColor: .systemGreen) : nil
            ) {
                onCopy()
                showCopyFeedback()
            }

            RowActionButton(
                systemImage: "scissors",
                title: strings.cut
            ) {
                onCut()
            }

            RowActionButton(
                systemImage: "xmark",
                title: strings.removeFromShelf
            ) {
                onRemove()
            }
        }
    }

    private func showCopyFeedback() {
        copyFeedbackTask?.cancel()

        withAnimation(.easeOut(duration: 0.12)) {
            didCopy = true
        }

        copyFeedbackTask = Task {
            try? await Task.sleep(for: .milliseconds(1_100))
            guard !Task.isCancelled else { return }

            withAnimation(.easeOut(duration: 0.12)) {
                didCopy = false
            }
        }
    }
}

/// A circular, hover-highlighted icon button used inside a shelf row.
private struct RowActionButton: View {
    let systemImage: String
    let title: String
    var tint: Color?
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint ?? Color.white.opacity(0.7))
                .frame(width: 24, height: 24)
                .background {
                    Circle()
                        .fill(Color.white.opacity(isHovered ? 0.12 : 0))
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovered = hovering
            }
        }
        .help(title)
        .accessibilityLabel(title)
    }
}
