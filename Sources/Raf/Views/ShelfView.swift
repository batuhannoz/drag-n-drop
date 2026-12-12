import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The complete contents of the shelf island.
struct ShelfView: View {
    @ObservedObject var model: ShelfModel
    let onAddFiles: () -> Void

    var body: some View {
        let listHeight = ShelfLayout.listHeight(forItemCount: model.items.count)
        let bubbleHeight = ShelfLayout.bubbleHeight(
            forItemCount: model.items.count,
            topInset: model.topInset
        )

        bubbleBody(listHeight: listHeight)
            .frame(width: ShelfLayout.width, height: bubbleHeight)
            .frame(
                width: model.isExpanded ? ShelfLayout.expandedWidth : model.compactSize.width,
                height: model.isExpanded ? bubbleHeight : model.compactSize.height,
                alignment: .top
            )
            .background { bubbleBackground }
            .overlay { border }
            .overlay { dropHighlight }
            .overlay(alignment: .bottom) { toast }
            .clipShape(IslandShape())
            .onDrop(
                of: [UTType.fileURL],
                isTargeted: $model.isDropTargeted,
                perform: handleDrop(providers:)
            )
            .environment(\.colorScheme, .dark)
            .animation(.easeOut(duration: 0.15), value: model.isDropTargeted)
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: model.toast)
            .frame(width: ShelfLayout.expandedWidth, height: bubbleHeight, alignment: .top)
    }

    private func bubbleBody(listHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: model.topInset)

            header
            hairline

            content
                .frame(height: listHeight)

            hairline
            footer
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "tray.full.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.accentColor)

            Text("Raf")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)

            Spacer(minLength: 8)

            ShelfTextButton(
                title: model.strings.pasteShelfItems,
                systemImage: "doc.on.clipboard"
            ) {
                model.pasteFromPasteboard()
            }
            .help(model.strings.pasteHelp)
        }
        .padding(.horizontal, 12)
        .frame(height: ShelfLayout.headerHeight)
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if model.items.isEmpty {
            emptyState
        } else {
            itemList
        }
    }

    private var itemList: some View {
        ScrollView {
            LazyVStack(spacing: ShelfLayout.rowSpacing) {
                ForEach(model.items) { item in
                    ShelfItemRow(
                        item: item,
                        strings: model.strings,
                        onOpen: {
                            NSWorkspace.shared.open(item.url)
                        },
                        onCopy: {
                            model.copy([item])
                        },
                        onCut: {
                            model.cut(item)
                        },
                        onReveal: {
                            NSWorkspace.shared.activateFileViewerSelecting([item.url])
                        },
                        onRemove: {
                            model.remove(item)
                        }
                    )
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, ShelfLayout.listPadding)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 7) {
            Image(systemName: model.isDropTargeted ? "arrow.down.circle.fill" : "tray.and.arrow.down")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(
                    model.isDropTargeted
                        ? AnyShapeStyle(Color.accentColor)
                        : AnyShapeStyle(Color.white.opacity(0.38))
                )
                .frame(height: 34)

            Text(model.strings.dropFilesHere)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.white)

            Text(model.strings.emptyStateSubtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(Color.white.opacity(0.55))

            ShelfTextButton(
                title: model.strings.orChooseFiles,
                systemImage: "plus"
            ) {
                onAddFiles()
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    model.isDropTargeted
                        ? AnyShapeStyle(Color.accentColor)
                        : AnyShapeStyle(Color.white.opacity(0.16)),
                    style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                )
                .padding(10)
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 6) {
            Text(model.countText)
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.45))

            Spacer(minLength: 0)

            if !model.items.isEmpty {
                ShelfTextButton(
                    title: model.strings.copyAll,
                    systemImage: "doc.on.doc"
                ) {
                    model.copy(model.items)
                }

                ShelfTextButton(
                    title: model.strings.clear,
                    systemImage: "trash",
                    tint: Color.white.opacity(0.55)
                ) {
                    model.clear()
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: ShelfLayout.footerHeight)
    }

    // MARK: - Chrome

    private var hairline: some View {
        Rectangle()
            .fill(Color.white.opacity(0.08))
            .frame(height: 1)
    }

    private var bubbleBackground: some View {
        Color.black
    }

    private var border: some View {
        IslandBorderShape()
            .stroke(Color.white.opacity(0.08), lineWidth: 1)
            .allowsHitTesting(false)
    }

    private var dropHighlight: some View {
        ZStack {
            IslandShape()
                .fill(Color.accentColor.opacity(0.1))

            IslandBorderShape()
                .stroke(Color.accentColor, lineWidth: 2)
        }
        .opacity(model.isDropTargeted ? 1 : 0)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var toast: some View {
        if let toast = model.toast {
            HStack(spacing: 5) {
                Image(systemName: toast.symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)

                Text(toast.text)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color(white: 0.16), in: Capsule())
            .overlay {
                Capsule()
                    .strokeBorder(Color.white.opacity(0.1), lineWidth: 1)
            }
            .padding(.bottom, ShelfLayout.footerHeight + 10)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .allowsHitTesting(false)
        }
    }

    // MARK: - Dropping

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.enumerated().filter { _, provider in
            provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }

        guard !fileProviders.isEmpty else { return false }

        let collector = DroppedURLColector()
        let group = DispatchGroup()

        for (index, provider) in fileProviders {
            group.enter()
            provider.loadObject(ofClass: NSURL.self) { object, _ in
                defer { group.leave() }
                guard let url = object as? URL else { return }
                collector.set(url, at: index)
            }
        }

        group.notify(queue: .main) {
            let urls = collector.urls()
            guard !urls.isEmpty else { return }

            Task { @MainActor in
                model.add(urls: urls)
            }
        }

        return true
    }
}

/// Thread-safe storage for file URLs delivered by `NSItemProvider` callbacks.
private final class DroppedURLColector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Int: URL] = [:]

    func set(_ url: URL, at index: Int) {
        lock.lock()
        defer { lock.unlock() }
        storage[index] = url
    }

    func urls() -> [URL] {
        lock.lock()
        defer { lock.unlock() }
        return storage.keys.sorted().compactMap { storage[$0] }
    }
}
