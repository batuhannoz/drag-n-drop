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
    @Published var isDropTargeted = false
    @Published var isExpanded = false
    @Published var topInset: CGFloat = ShelfLayout.minimumTopInset
    @Published var compactSize = CGSize(
        width: ShelfLayout.fallbackCompactWidth,
        height: ShelfLayout.minimumCompactHeight
    )
    @Published private(set) var toast: ShelfToast?

    private static let storageKey = "raf.shelf.paths.v1"

    private let defaults: UserDefaults
    private var toastTask: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        restore()
    }

    var isEmpty: Bool {
        items.isEmpty
    }

    var countText: String {
        items.count == 1 ? "1 öğe" : "\(items.count) öğe"
    }

    // MARK: - Adding and removing

    func add(urls: [URL]) {
        guard !urls.isEmpty else { return }

        var knownPaths = Set(items.map(\.id))
        var newItems: [ShelfItem] = []

        for url in urls {
            guard let item = ShelfItem.make(url: url), !knownPaths.contains(item.id) else {
                continue
            }

            knownPaths.insert(item.id)
            newItems.append(item)
        }

        guard !newItems.isEmpty else {
            showToast("Öğe zaten rafta", symbol: "info.circle.fill")
            return
        }

        items.insert(contentsOf: newItems, at: 0)
        persist()
        showToast(
            newItems.count == 1 ? "1 öğe eklendi" : "\(newItems.count) öğe eklendi",
            symbol: "checkmark.circle.fill"
        )
    }

    func remove(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
        persist()
        showToast("Raftan kaldırıldı", symbol: "minus.circle.fill")
    }

    func clear() {
        guard !items.isEmpty else { return }

        items.removeAll()
        persist()
        showToast("Raf temizlendi", symbol: "trash.fill")
    }

    // MARK: - Clipboard

    func copy(_ items: [ShelfItem]) {
        guard !items.isEmpty else { return }

        guard writeToPasteboard(items) else {
            showToast("Panoya yazılamadı", symbol: "exclamationmark.triangle.fill")
            return
        }

        showToast(
            items.count == 1 ? "Kopyalandı" : "\(items.count) öğe kopyalandı",
            symbol: "doc.on.doc.fill"
        )
    }

    /// Copies the item to the pasteboard and removes it from the shelf.
    ///
    /// The file on disk is left untouched.
    func cut(_ item: ShelfItem) {
        guard writeToPasteboard([item]) else {
            showToast("Panoya yazılamadı", symbol: "exclamationmark.triangle.fill")
            return
        }

        items.removeAll { $0.id == item.id }
        persist()
        showToast("Kesildi", symbol: "scissors")
    }

    func pasteFromPasteboard() {
        let urls = Self.fileURLs(on: .general)

        guard !urls.isEmpty else {
            showToast("Panoda dosya yok", symbol: "doc.on.clipboard")
            return
        }

        add(urls: urls)
    }

    // MARK: - Persistence

    private func restore() {
        guard let paths = defaults.stringArray(forKey: Self.storageKey) else { return }

        let restored = paths.compactMap { path in
            ShelfItem.make(url: URL(fileURLWithPath: path))
        }

        items = restored

        if restored.count != paths.count {
            persist()
        }
    }

    private func persist() {
        defaults.set(items.map(\.url.path), forKey: Self.storageKey)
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

    private func showToast(_ text: String, symbol: String) {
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
