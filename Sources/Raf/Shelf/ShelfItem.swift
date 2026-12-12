import AppKit
import UniformTypeIdentifiers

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

    private var fileResourceValues: URLResourceValues? {
        try? url.resourceValues(
            forKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey]
        )
    }

    var isDirectory: Bool {
        fileResourceValues?.isDirectory
            ?? FileManager.default.fileExists(atPath: url.path, isDirectory: nil)
    }

    /// On-disk size in bytes; folders report 0.
    var fileSizeBytes: Int64 {
        guard !isDirectory else { return 0 }
        return Int64(fileResourceValues?.fileSize ?? 0)
    }

    var modificationDate: Date? {
        fileResourceValues?.contentModificationDate
    }

    /// Coarse kind used for type sorting/grouping, derived from the
    /// uniform type of the file extension.
    var category: ShelfItemCategory {
        if isDirectory {
            return .folder
        }

        guard let type = UTType(filenameExtension: url.pathExtension) else {
            return .other
        }

        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .archive) { return .archive }

        let documentExtensions: Set<String> = [
            "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key",
            "rtf", "odt", "ods", "odp", "md", "txt", "csv", "json", "xml", "html", "htm",
        ]
        if documentExtensions.contains(url.pathExtension.lowercased()) {
            return .document
        }
        if type.conforms(to: .text) { return .document }

        return .other
    }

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
