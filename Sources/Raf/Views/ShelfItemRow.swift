import AppKit
import QuickLookThumbnailing
import SwiftUI

/// Shows a real file thumbnail for images while keeping distinct system
/// artwork for folders and all other file types.
private struct ShelfItemThumbnail: View {
    let item: ShelfItem
    let size: CGFloat

    @State private var imageThumbnail: NSImage?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Group {
                if item.category == .image, let imageThumbnail {
                    Image(nsImage: imageThumbnail)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                } else {
                    Image(nsImage: item.icon)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .padding(size * 0.12)
                }
            }
            .frame(width: size, height: size)
            .background(
                LinearGradient(
                    colors: [Color.white.opacity(0.10), Color.white.opacity(0.04)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            }

            if item.isDirectory {
                Image(systemName: "folder.fill")
                    .font(.system(size: max(7, size * 0.23), weight: .bold))
                    .foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.32))
                    .padding(2)
                    .background(.black.opacity(0.78), in: Circle())
                    .offset(x: 2, y: 2)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: item.id) {
            guard item.category == .image else { return }
            let request = QLThumbnailGenerator.Request(
                fileAt: item.url,
                size: CGSize(width: size, height: size),
                scale: 2,
                representationTypes: .thumbnail
            )
            guard
                let representation = try? await QLThumbnailGenerator.shared
                    .generateBestRepresentation(for: request),
                !Task.isCancelled
            else { return }
            imageThumbnail = representation.nsImage
        }
    }
}

/// A single file row with selection, pin indicator, and hover-only quick actions.
struct ShelfItemRow: View {
    let item: ShelfItem
    let strings: AppStrings
    let isSelected: Bool
    let onSelect: (_ extending: Bool, _ range: Bool) -> Void
    let onOpen: () -> Void
    let onQuickLook: () -> Void
    let onShare: () -> Void
    let onTogglePin: () -> Void
    let onCopy: () -> Void
    let onCut: () -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void

    @State private var isHovered = false
    @State private var didCopy = false
    @State private var copyFeedbackTask: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 11) {
            ShelfItemThumbnail(item: item, size: 38)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if item.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                    }

                    Text(item.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Text(item.detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.48))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            actions
                .opacity(isHovered ? 1 : 0)
                .offset(x: isHovered ? 0 : 6)
                .scaleEffect(isHovered ? 1 : 0.92)
                .allowsHitTesting(isHovered)
        }
        .padding(.leading, 9)
        .padding(.trailing, 7)
        .frame(height: ShelfLayout.rowHeight)
        .background {
            RoundedRectangle(cornerRadius: RafRadius.row, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [rowBackgroundColor, rowBackgroundColor.opacity(0.52)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(
                    color: isSelected || isHovered
                        ? (isSelected ? Color.accentColor.opacity(0.22) : Color.black.opacity(0.22))
                        : .clear,
                    radius: isSelected ? 10 : 6,
                    y: 2
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: RafRadius.row, style: .continuous)
                .strokeBorder(
                    isSelected
                        ? Color.accentColor.opacity(0.75)
                        : Color.white.opacity(isHovered ? 0.14 : 0.045),
                    lineWidth: isSelected ? 1.25 : 1
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: RafRadius.row, style: .continuous))
        .onHover { hovering in
            withAnimation(RafAnimation.snappy) {
                isHovered = hovering
            }
        }
        .animation(RafAnimation.snappy, value: isHovered)
        .animation(RafAnimation.snappy, value: isSelected)
        .onTapGesture(count: 2) {
            onOpen()
        }
        .simultaneousGesture(
            TapGesture(count: 1).onEnded {
                let flags = NSEvent.modifierFlags
                onSelect(flags.contains(.command), flags.contains(.shift))
            }
        )
        .onDrag {
            NSItemProvider(contentsOf: item.url)
                ?? NSItemProvider(object: item.url as NSURL)
        }
        .modifier(
            ShelfItemContextMenuModifier(
                item: item,
                strings: strings,
                onOpen: onOpen,
                onQuickLook: onQuickLook,
                onShare: onShare,
                onTogglePin: onTogglePin,
                onCopy: onCopy,
                onCut: onCut,
                onReveal: onReveal,
                onRemove: onRemove
            )
        )
        .help(item.url.path)
        .onDisappear {
            copyFeedbackTask?.cancel()
        }
    }

    private var rowBackgroundColor: Color {
        if isSelected {
            return Color.accentColor.opacity(0.20)
        }
        return Color.white.opacity(isHovered ? 0.085 : 0.03)
    }

    private var actions: some View {
        HStack(spacing: 1) {
            RowActionButton(
                systemImage: "eye",
                title: strings.quickLook
            ) {
                onQuickLook()
            }

            RowActionButton(
                systemImage: item.isPinned ? "pin.fill" : "pin",
                title: item.isPinned ? strings.unpin : strings.pin,
                tint: item.isPinned ? Color.accentColor : nil
            ) {
                onTogglePin()
            }

            RowActionButton(
                systemImage: "square.and.arrow.up",
                title: strings.share
            ) {
                onShare()
            }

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
                title: strings.removeFromShelf,
                tint: Color(nsColor: .systemRed)
            ) {
                onRemove()
            }
        }
    }

    private func showCopyFeedback() {
        copyFeedbackTask?.cancel()

        withAnimation(RafAnimation.micro) {
            didCopy = true
        }

        copyFeedbackTask = Task {
            try? await Task.sleep(for: .milliseconds(1_100))
            guard !Task.isCancelled else { return }

            withAnimation(RafAnimation.micro) {
                didCopy = false
            }
        }
    }
}

/// The right-click menu shared by the list row and the grid cell.
private struct ShelfItemContextMenuModifier: ViewModifier {
    let item: ShelfItem
    let strings: AppStrings
    let onOpen: () -> Void
    let onQuickLook: () -> Void
    let onShare: () -> Void
    let onTogglePin: () -> Void
    let onCopy: () -> Void
    let onCut: () -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void

    func body(content: Content) -> some View {
        content.contextMenu {
            Button(strings.open) { onOpen() }
            Button(strings.quickLook) { onQuickLook() }
            Button(strings.revealInFinder) { onReveal() }
            Button(strings.share) { onShare() }

            Divider()

            Button(item.isPinned ? strings.unpin : strings.pin) { onTogglePin() }
            Button(strings.copy) { onCopy() }
            Button(strings.cut) { onCut() }

            Divider()

            Button(strings.removeFromShelf, role: .destructive) { onRemove() }
        }
    }
}

/// A grid cell with the same selection/drag/context-menu behavior as the
/// list row, sized to `ShelfLayout.gridCellHeight`.
struct ShelfItemGridCell: View {
    let item: ShelfItem
    let strings: AppStrings
    let isSelected: Bool
    let onSelect: (_ extending: Bool, _ range: Bool) -> Void
    let onOpen: () -> Void
    let onQuickLook: () -> Void
    let onShare: () -> Void
    let onTogglePin: () -> Void
    let onCopy: () -> Void
    let onCut: () -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void

    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 4) {
            ZStack(alignment: .topTrailing) {
                ShelfItemThumbnail(item: item, size: 32)

                if item.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(3.5)
                        .background(Circle().fill(Color.black.opacity(0.65)))
                        .offset(x: 7, y: -6)
                }
            }

            Text(item.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .truncationMode(.middle)
                .frame(height: 26, alignment: .top)

            Text(item.detail)
                .font(.system(size: 9.5))
                .foregroundStyle(Color.white.opacity(0.48))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .frame(height: ShelfLayout.gridCellHeight - 6)
        .background {
            RoundedRectangle(cornerRadius: RafRadius.card, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [cellBackgroundColor, cellBackgroundColor.opacity(0.55)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(
                    color: isSelected
                        ? Color.accentColor.opacity(0.20)
                        : (isHovered ? Color.black.opacity(0.20) : .clear),
                    radius: 8,
                    y: 2
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: RafRadius.card, style: .continuous)
                .strokeBorder(cellStrokeColor, lineWidth: isSelected ? 1.25 : 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: RafRadius.card, style: .continuous))
        .onHover { hovering in
            withAnimation(RafAnimation.snappy) {
                isHovered = hovering
            }
        }
        .animation(RafAnimation.snappy, value: isSelected)
        .onTapGesture(count: 2) {
            onOpen()
        }
        .simultaneousGesture(
            TapGesture(count: 1).onEnded {
                let flags = NSEvent.modifierFlags
                onSelect(flags.contains(.command), flags.contains(.shift))
            }
        )
        .onDrag {
            NSItemProvider(contentsOf: item.url)
                ?? NSItemProvider(object: item.url as NSURL)
        }
        .modifier(
            ShelfItemContextMenuModifier(
                item: item,
                strings: strings,
                onOpen: onOpen,
                onQuickLook: onQuickLook,
                onShare: onShare,
                onTogglePin: onTogglePin,
                onCopy: onCopy,
                onCut: onCut,
                onReveal: onReveal,
                onRemove: onRemove
            )
        )
        .help(item.url.path)
    }

    private var cellBackgroundColor: Color {
        if isSelected {
            return Color.accentColor.opacity(0.19)
        }
        return Color.white.opacity(isHovered ? 0.085 : 0.03)
    }

    private var cellStrokeColor: Color {
        if isSelected {
            return Color.accentColor.opacity(0.7)
        }
        return Color.white.opacity(isHovered ? 0.14 : 0.05)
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
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(tint ?? Color.white.opacity(isHovered ? 0.95 : 0.72))
                .frame(width: 22, height: 22)
                .background {
                    Circle()
                        .fill(Color.white.opacity(isHovered ? 0.14 : 0.05))
                }
                .overlay {
                    Circle()
                        .strokeBorder(Color.white.opacity(isHovered ? 0.16 : 0.06), lineWidth: 1)
                }
                .scaleEffect(isHovered ? 1.08 : 1)
                .contentShape(Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(RafPressButtonStyle(scale: 0.88))
        .onHover { hovering in
            withAnimation(RafAnimation.snappy) {
                isHovered = hovering
            }
        }
        .help(title)
        .accessibilityLabel(title)
    }
}
