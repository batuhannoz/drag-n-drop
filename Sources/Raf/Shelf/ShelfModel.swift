import AppKit
import Combine
import Foundation

/// Transient confirmation shown at the bottom of the shelf.
struct ShelfToast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let symbol: String
}

/// The data model behind the shelf.
///
/// All mutations happen on the main actor because they build AppKit icons and
/// persist immediately. File contents are never copied or moved: the shelf is
/// a lightweight, non-destructive staging area.
@MainActor
final class ShelfModel: ObservableObject {
    @Published private(set) var items: [ShelfItem] = []
    @Published private(set) var selectedIDs: Set<String> = []
    @Published var isDropTargeted = false
    @Published var isExpanded = false
    @Published var isMediaBarVisible = true
    @Published var isClipboardHistoryVisible = false
    @Published var topInset: CGFloat = ShelfLayout.minimumTopInset
    @Published var compactSize = CGSize(
        width: ShelfLayout.fallbackCompactWidth,
        height: ShelfLayout.minimumCompactHeight
    )
    @Published private(set) var toast: ShelfToast?

    /// The UI language. English by default; changeable from the status menu.
    @Published private(set) var language: AppLanguage
    @Published private(set) var appearance: IslandAppearance
    @Published private(set) var multiMonitorBehavior: MultiMonitorBehavior
    @Published private(set) var globalHotkeyEnabled: Bool
    @Published var launchAtLoginEnabled: Bool
    @Published private(set) var animateMusicVisualizer: Bool
    @Published private(set) var showMusicWhenClosed: Bool
    @Published private(set) var hideWhenFullScreen: Bool
    @Published private(set) var quickPasteEnabled: Bool

    private static let storageKey = "raf.shelf.paths.v1"
    private static let pinnedKey = "raf.shelf.pinned.v1"
    private static let languageKey = "raf.language.v1"
    private static let appearanceKey = "raf.appearance.v1"
    private static let multiMonitorKey = "raf.multiMonitor.v1"
    private static let hotkeyKey = "raf.globalHotkey.v1"
    private static let animateMusicVisualizerKey = "raf.animateMusicVisualizer.v1"
    private static let showMusicWhenClosedKey = "raf.showMusicWhenClosed.v1"
    private static let hideWhenFullScreenKey = "raf.hideWhenFullScreen.v1"
    private static let quickPasteKey = "raf.quickPaste.v1"

    private let defaults: UserDefaults
    private var lastSelectedID: String?
    private var toastTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedLanguage = defaults.string(forKey: Self.languageKey)
        self.language = storedLanguage.flatMap(AppLanguage.init(rawValue:)) ?? .english

        let storedAppearance = defaults.string(forKey: Self.appearanceKey)
        let parsedAppearance = storedAppearance.flatMap(IslandAppearance.init(rawValue:)) ?? .pureBlack
        if #unavailable(macOS 26.0), parsedAppearance == .liquidGlass {
            self.appearance = .pureBlack
        } else {
            self.appearance = parsedAppearance
        }

        let storedMultiMonitor = defaults.string(forKey: Self.multiMonitorKey)
        self.multiMonitorBehavior =
            storedMultiMonitor.flatMap(MultiMonitorBehavior.init(rawValue:)) ?? .followCursor
        if defaults.object(forKey: Self.animateMusicVisualizerKey) == nil {
            self.animateMusicVisualizer = true
        } else {
            self.animateMusicVisualizer = defaults.bool(forKey: Self.animateMusicVisualizerKey)
        }

        if defaults.object(forKey: Self.showMusicWhenClosedKey) == nil {
            self.showMusicWhenClosed = true
        } else {
            self.showMusicWhenClosed = defaults.bool(forKey: Self.showMusicWhenClosedKey)
        }

        if defaults.object(forKey: Self.hideWhenFullScreenKey) == nil {
            self.hideWhenFullScreen = true
        } else {
            self.hideWhenFullScreen = defaults.bool(forKey: Self.hideWhenFullScreenKey)
        }

        if defaults.object(forKey: Self.quickPasteKey) == nil {
            self.quickPasteEnabled = true
        } else {
            self.quickPasteEnabled = defaults.bool(forKey: Self.quickPasteKey)
        }

        if defaults.object(forKey: Self.hotkeyKey) == nil {
            self.globalHotkeyEnabled = true
        } else {
            self.globalHotkeyEnabled = defaults.bool(forKey: Self.hotkeyKey)
        }

        self.launchAtLoginEnabled = LaunchAtLoginManager.isEnabled
        restore()
    }

    /// All user-facing strings for the current language.
    var strings: AppStrings {
        AppStrings(language: language)
    }

    /// Switches the UI language and persists the choice. Rows are rebuilt so
    /// baked-in details such as "Folder" / "Klasör" follow the language too.
    func setLanguage(_ newLanguage: AppLanguage) {
        guard language != newLanguage else { return }

        language = newLanguage
        defaults.set(newLanguage.rawValue, forKey: Self.languageKey)
        items = items.compactMap {
            ShelfItem.make(url: $0.url, language: newLanguage, isPinned: $0.isPinned)
        }
    }

    func setAppearance(_ newAppearance: IslandAppearance) {
        guard appearance != newAppearance else { return }
        appearance = newAppearance
        defaults.set(newAppearance.rawValue, forKey: Self.appearanceKey)
    }

    func setMultiMonitorBehavior(_ newBehavior: MultiMonitorBehavior) {
        guard multiMonitorBehavior != newBehavior else { return }
        multiMonitorBehavior = newBehavior
        defaults.set(newBehavior.rawValue, forKey: Self.multiMonitorKey)
    }

    func setAnimateMusicVisualizer(_ enabled: Bool) {
        guard animateMusicVisualizer != enabled else { return }
        animateMusicVisualizer = enabled
        defaults.set(enabled, forKey: Self.animateMusicVisualizerKey)
    }

    func setShowMusicWhenClosed(_ enabled: Bool) {
        guard showMusicWhenClosed != enabled else { return }
        showMusicWhenClosed = enabled
        defaults.set(enabled, forKey: Self.showMusicWhenClosedKey)
    }

    func setHideWhenFullScreen(_ enabled: Bool) {
        guard hideWhenFullScreen != enabled else { return }
        hideWhenFullScreen = enabled
        defaults.set(enabled, forKey: Self.hideWhenFullScreenKey)
    }

    func setQuickPasteEnabled(_ enabled: Bool) {
        guard quickPasteEnabled != enabled else { return }
        quickPasteEnabled = enabled
        defaults.set(enabled, forKey: Self.quickPasteKey)
    }

    func setGlobalHotkeyEnabled(_ enabled: Bool) {
        guard globalHotkeyEnabled != enabled else { return }
        globalHotkeyEnabled = enabled
        defaults.set(enabled, forKey: Self.hotkeyKey)
    }

    func setLaunchAtLoginEnabled(_ enabled: Bool) {
        if LaunchAtLoginManager.setEnabled(enabled) {
            launchAtLoginEnabled = enabled
        } else {
            launchAtLoginEnabled = LaunchAtLoginManager.isEnabled
        }
    }

    var isEmpty: Bool {
        items.isEmpty
    }

    var countText: String {
        strings.countText(items.count)
    }

    var selectedItems: [ShelfItem] {
        items.filter { selectedIDs.contains($0.id) }
    }

    var hasMultipleSelection: Bool {
        selectedIDs.count > 1
    }

    // MARK: - Selection

    func select(_ item: ShelfItem, extending: Bool = false, range: Bool = false) {
        if range, let anchorID = lastSelectedID,
            let anchorIndex = items.firstIndex(where: { $0.id == anchorID }),
            let targetIndex = items.firstIndex(where: { $0.id == item.id })
        {
            let lower = min(anchorIndex, targetIndex)
            let upper = max(anchorIndex, targetIndex)
            let rangeIDs = items[lower...upper].map(\.id)
            if extending {
                selectedIDs.formUnion(rangeIDs)
            } else {
                selectedIDs = Set(rangeIDs)
            }
        } else if extending {
            if selectedIDs.contains(item.id) {
                selectedIDs.remove(item.id)
            } else {
                selectedIDs.insert(item.id)
            }
            lastSelectedID = item.id
        } else {
            selectedIDs = [item.id]
            lastSelectedID = item.id
        }
    }

    func clearSelection() {
        selectedIDs.removeAll()
        lastSelectedID = nil
    }

    // MARK: - Adding, pinning, and removing

    func add(urls: [URL]) {
        guard !urls.isEmpty else { return }

        var knownPaths = Set(items.map(\.id))
        var newItems: [ShelfItem] = []

        for url in urls {
            guard
                let item = ShelfItem.make(url: url, language: language),
                !knownPaths.contains(item.id)
            else {
                continue
            }

            knownPaths.insert(item.id)
            newItems.append(item)
        }

        guard !newItems.isEmpty else {
            showToast(strings.itemAlreadyOnShelf, symbol: "info.circle.fill")
            return
        }

        items.insert(contentsOf: newItems, at: 0)
        persist()
        showToast(
            strings.itemsAddedText(newItems.count),
            symbol: "checkmark.circle.fill"
        )
    }

    func addDroppedImage(_ image: NSImage) {
        guard let url = SnippetStore.saveImage(image) else { return }
        add(urls: [url])
    }

    func addDroppedText(_ text: String) {
        guard let url = SnippetStore.saveText(text) else { return }
        add(urls: [url])
    }

    func togglePin(_ item: ShelfItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].isPinned.toggle()
        let isPinned = items[index].isPinned
        persist()
        showToast(
            isPinned ? strings.itemPinned : strings.itemUnpinned,
            symbol: isPinned ? "pin.fill" : "pin.slash"
        )
    }

    func remove(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
        selectedIDs.remove(item.id)
        if lastSelectedID == item.id {
            lastSelectedID = nil
        }
        persist()
        showToast(strings.removedFromShelf, symbol: "minus.circle.fill")
    }

    func removeSelected() {
        let targets = selectedIDs
        guard !targets.isEmpty else { return }
        items.removeAll { targets.contains($0.id) }
        clearSelection()
        persist()
        showToast(strings.removedFromShelf, symbol: "minus.circle.fill")
    }

    func clear() {
        guard !items.isEmpty else { return }

        let hasPinned = items.contains(where: \.isPinned)
        items.removeAll { !$0.isPinned }
        selectedIDs = selectedIDs.intersection(Set(items.map(\.id)))
        persist()

        if hasPinned && !items.isEmpty {
            showToast(strings.pinnedItemsKept, symbol: "pin.fill")
        } else {
            showToast(strings.shelfCleared, symbol: "trash.fill")
        }
    }

    /// Items the send-to bar acts on: the multi-selection, or everything.
    var sendTargetItems: [ShelfItem] {
        selectedItems.isEmpty ? items : selectedItems
    }

    /// Copies the send targets into a folder without moving the originals.
    func copySendTargetsToDirectory(_ directory: URL) {
        let sources = sendTargetItems.map(\.url)
        guard !sources.isEmpty else { return }

        var copied = 0
        for url in sources {
            var target = directory.appendingPathComponent(url.lastPathComponent)
            var suffix = 2
            while FileManager.default.fileExists(atPath: target.path) {
                let stem = url.deletingPathExtension().lastPathComponent
                let ext = url.pathExtension
                let renamed = ext.isEmpty ? "\(stem) \(suffix)" : "\(stem) \(suffix).\(ext)"
                target = directory.appendingPathComponent(renamed)
                suffix += 1
            }
            if (try? FileManager.default.copyItem(at: url, to: target)) != nil {
                copied += 1
            }
        }

        if copied > 0 {
            showToast(strings.copiedToFolderText(copied), symbol: "folder.fill")
        } else {
            showToast(strings.clipboardWriteFailed, symbol: "exclamationmark.triangle.fill")
        }
    }

    func zipSelected() {
        let targets = selectedItems
        guard !targets.isEmpty else { return }

        let urls = targets.map(\.url)
        Task.detached(priority: .userInitiated) {
            let archiveURL = SnippetStore.createZipArchive(from: urls)
            await MainActor.run { [weak self] in
                guard let self else { return }
                if let archiveURL {
                    self.add(urls: [archiveURL])
                    self.showToast(self.strings.archiveCreated, symbol: "doc.zipper")
                } else {
                    self.showToast(self.strings.archiveFailed, symbol: "exclamationmark.triangle.fill")
                }
            }
        }
    }

    // MARK: - Clipboard

    func copy(_ items: [ShelfItem]) {
        guard !items.isEmpty else { return }

        guard writeToPasteboard(items) else {
            showToast(strings.clipboardWriteFailed, symbol: "exclamationmark.triangle.fill")
            return
        }

        showToast(
            strings.itemsCopiedText(items.count),
            symbol: "doc.on.doc.fill"
        )
    }

    /// Copies the item to the pasteboard and removes it from the shelf.
    ///
    /// The file on disk is left untouched.
    func cut(_ item: ShelfItem) {
        guard writeToPasteboard([item]) else {
            showToast(strings.clipboardWriteFailed, symbol: "exclamationmark.triangle.fill")
            return
        }

        items.removeAll { $0.id == item.id }
        persist()
        showToast(strings.cutDone, symbol: "scissors")
    }

    func pasteFromPasteboard() {
        let urls = Self.fileURLs(on: .general)
        if !urls.isEmpty {
            add(urls: urls)
            return
        }

        if let image = NSImage(pasteboard: .general),
            let savedURL = SnippetStore.saveImage(image)
        {
            add(urls: [savedURL])
            return
        }

        if let text = NSPasteboard.general.string(forType: .string),
            let savedURL = SnippetStore.saveText(text)
        {
            add(urls: [savedURL])
            return
        }

        showToast(strings.noFilesOnClipboard, symbol: "doc.on.clipboard")
    }

    // MARK: - Persistence

    private func restore() {
        guard let paths = defaults.stringArray(forKey: Self.storageKey) else { return }
        let pinnedPaths = Set(defaults.stringArray(forKey: Self.pinnedKey) ?? [])

        let restored = paths.compactMap { path in
            ShelfItem.make(
                url: URL(fileURLWithPath: path),
                language: language,
                isPinned: pinnedPaths.contains(path)
            )
        }

        items = restored

        if restored.count != paths.count {
            persist()
        }
    }

    private func persist() {
        defaults.set(items.map(\.url.path), forKey: Self.storageKey)
        defaults.set(items.filter(\.isPinned).map(\.url.path), forKey: Self.pinnedKey)
    }

    // MARK: - Helpers

    private func writeToPasteboard(_ items: [ShelfItem]) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.writeObjects(items.map { $0.url as NSURL })
    }

    private static func fileURLs(on pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]

        let objects =
            pasteboard.readObjects(
                forClasses: [NSURL.self],
                options: options
            ) ?? []

        return objects.compactMap { object in
            if let url = object as? URL {
                return url
            }
            if let url = object as? NSURL {
                return url as URL
            }
            return nil
        }
    }

    func showToast(_ text: String, symbol: String) {
        let toast = ShelfToast(text: text, symbol: symbol)
        self.toast = toast
        toastTask?.cancel()

        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1_700))

            guard !Task.isCancelled, self?.toast?.id == toast.id else { return }
            self?.toast = nil
        }
    }
}
