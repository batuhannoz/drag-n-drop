import AppKit

/// A file or folder currently shown on the shelf.
///
/// The shelf only stores references to items on disk. Removing an item from
/// the shelf never deletes the underlying file.
struct ShelfItem: Identifiable, Hashable {
    let url: URL
    let name: String
    let detail: String
    let icon: NSImage
    var isPinned: Bool = false

    var id: String { url.path }

    static func == (lhs: ShelfItem, rhs: ShelfItem) -> Bool {
        lhs.url == rhs.url && lhs.isPinned == rhs.isPinned
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(url)
        hasher.combine(isPinned)
    }

    /// Creates a display model for an existing file URL.
    ///
    /// Returns `nil` when the file no longer exists. `language` only affects
    /// the fallback folder detail shown when the system provides no type
    /// description.
    @MainActor
    static func make(
        url: URL,
        language: AppLanguage = .english,
        isPinned: Bool = false
    ) -> ShelfItem? {
        let standardizedURL = url.standardizedFileURL
        var isDirectory: ObjCBool = false

        guard
            FileManager.default.fileExists(
                atPath: standardizedURL.path,
                isDirectory: &isDirectory
            )
        else {
            return nil
        }

        let resources = try? standardizedURL.resourceValues(
            forKeys: [.fileSizeKey, .localizedTypeDescriptionKey]
        )
        let icon = NSWorkspace.shared.icon(forFile: standardizedURL.path)
        icon.size = NSSize(width: 32, height: 32)

        let name = FileManager.default.displayName(atPath: standardizedURL.path)
        let typeDescription = resources?.localizedTypeDescription
        let detail: String

        if isDirectory.boolValue {
            if let type = typeDescription, !type.isEmpty {
                detail = type
            } else {
                detail = AppStrings(language: language).folder
            }
        } else {
            let byteCount = Int64(resources?.fileSize ?? 0)
            let size = ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)

            if let type = typeDescription, !type.isEmpty {
                detail = "\(size) · \(type)"
            } else {
                detail = size
            }
        }

        return ShelfItem(
            url: standardizedURL,
            name: name,
            detail: detail,
            icon: icon,
            isPinned: isPinned
        )
    }
}
