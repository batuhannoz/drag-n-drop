import AppKit
import Combine
import CryptoKit
import Foundation

/// The kind of content captured from the system clipboard.
enum ClipboardEntryKind: String, Codable, Sendable {
    case text
    case image
    case files
}

/// One item in the clipboard history. Image data lives on disk, everything
/// else is small enough to persist in the history's JSON file.
struct ClipboardEntry: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let kind: ClipboardEntryKind
    let createdAt: Date
    let title: String
    let subtitle: String
    let text: String?
    let imageFilename: String?
    let filePaths: [String]
    let fingerprint: String

    var fileURLs: [URL] {
        filePaths.map { URL(fileURLWithPath: $0) }
    }
}

/// Records the last clipboard changes and lets the shelf show and restore them.
///
/// Polling `changeCount` is the only public, sandbox-friendly way to observe
/// the system pasteboard. Concealed entries (password managers) are ignored.
@MainActor
final class ClipboardHistoryController: ObservableObject {
    @Published private(set) var entries: [ClipboardEntry] = []

    private static let maximumEntries = 24
    private let storageDirectory: URL
    private let historyFile: URL
    private let pasteboard: NSPasteboard
    private var pollTimer: Timer?
    private var lastChangeCount = -1

    init(storageDirectory: URL? = nil, pasteboard: NSPasteboard = .general) {
        let base = storageDirectory ?? Self.defaultStorageDirectory
        self.storageDirectory = base
        self.historyFile = base.appendingPathComponent("history.json")
        self.pasteboard = pasteboard
        load()
    }

    /// Captures immediately if the pasteboard changed since the last check.
    /// Exposed for tests and for app activation.
    func captureNow() {
        captureIfChanged()
    }

    func start() {
        guard pollTimer == nil else { return }
        captureIfChanged()

        let timer = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.captureIfChanged()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    func clear() {
        let imageURLs = entries.compactMap(\.imageFilename).map { storageDirectory.appendingPathComponent($0) }
        entries = []
        for url in imageURLs {
            try? FileManager.default.removeItem(at: url)
        }
        persist()
    }

    func remove(_ entry: ClipboardEntry) {
        entries.removeAll { $0.id == entry.id }
        if let filename = entry.imageFilename {
            try? FileManager.default.removeItem(at: storageDirectory.appendingPathComponent(filename))
        }
        persist()
    }

    @discardableResult
    func copyToPasteboard(_ entry: ClipboardEntry) -> Bool {
        pasteboard.clearContents()

        switch entry.kind {
        case .text:
            guard let text = entry.text else { return false }
            return pasteboard.setString(text, forType: .string)
        case .files:
            let urls = entry.fileURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
            guard !urls.isEmpty else { return false }
            return pasteboard.writeObjects(urls.map { $0 as NSURL })
        case .image:
            guard
                let filename = entry.imageFilename,
                let image = NSImage(contentsOf: storageDirectory.appendingPathComponent(filename))
            else {
                return false
            }
            return pasteboard.writeObjects([image])
        }
    }

    // MARK: - Capture

    private func captureIfChanged() {
        guard pasteboard.changeCount != lastChangeCount else { return }
        lastChangeCount = pasteboard.changeCount

        guard !isConcealed(pasteboard) else { return }
        guard let captured = capture(from: pasteboard) else { return }

        if entries.first?.fingerprint == captured.fingerprint {
            return
        }

        entries.removeAll { $0.fingerprint == captured.fingerprint }
        entries.insert(captured, at: 0)

        if entries.count > Self.maximumEntries {
            let removed = entries.suffix(from: Self.maximumEntries)
            for entry in removed {
                if let filename = entry.imageFilename {
                    try? FileManager.default.removeItem(at: storageDirectory.appendingPathComponent(filename))
                }
            }
            entries = Array(entries.prefix(Self.maximumEntries))
        }

        persist()
    }

    private func capture(from pasteboard: NSPasteboard) -> ClipboardEntry? {
        let now = Date()

        let fileURLs = Self.fileURLs(on: pasteboard)
        if !fileURLs.isEmpty {
            let names = fileURLs.map(\.lastPathComponent)
            let title = names.first ?? "Files"
            let subtitle = names.count == 1 ? "File" : "\(names.count) files"
            let fingerprint = Self.fingerprint(
                kind: .files,
                value: fileURLs.map(\.path).joined(separator: "\u{1F}")
            )
            return ClipboardEntry(
                id: UUID(),
                kind: .files,
                createdAt: now,
                title: title,
                subtitle: subtitle,
                text: nil,
                imageFilename: nil,
                filePaths: fileURLs.map(\.path),
                fingerprint: fingerprint
            )
        }

        if let image = NSImage(pasteboard: pasteboard), let data = Self.pngData(for: image) {
            try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
            let filename = "clipboard-\(Self.filenameFormatter.string(from: now))-\(UUID().uuidString.prefix(6)).png"
            let imageURL = storageDirectory.appendingPathComponent(filename)
            guard (try? data.write(to: imageURL, options: .atomic)) != nil else { return nil }

            return ClipboardEntry(
                id: UUID(),
                kind: .image,
                createdAt: now,
                title: "Image",
                subtitle: Self.byteCountText(data.count),
                text: nil,
                imageFilename: filename,
                filePaths: [],
                fingerprint: Self.fingerprint(kind: .image, value: data.base64EncodedString())
            )
        }

        if let text = pasteboard.string(forType: .string),
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            let title =
                text
                .components(separatedBy: .newlines)
                .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })?
                .trimmingCharacters(in: .whitespaces) ?? text
            let subtitle = Self.byteCountText(text.utf8.count)
            return ClipboardEntry(
                id: UUID(),
                kind: .text,
                createdAt: now,
                title: String(title.prefix(120)),
                subtitle: subtitle,
                text: text,
                imageFilename: nil,
                filePaths: [],
                fingerprint: Self.fingerprint(kind: .text, value: text)
            )
        }

        return nil
    }

    private func isConcealed(_ pasteboard: NSPasteboard) -> Bool {
        let types = pasteboard.types ?? []
        return types.contains { type in
            let value = type.rawValue.lowercased()
            return value.contains("concealed")
                || value.contains("transient")
                || value.contains("onepassword")
                || value.contains("passwordmanager")
        }
    }

    // MARK: - Persistence

    private func load() {
        guard
            let data = try? Data(contentsOf: historyFile),
            let decoded = try? JSONDecoder().decode([ClipboardEntry].self, from: data)
        else {
            return
        }

        entries = decoded.filter { entry in
            guard let filename = entry.imageFilename else { return true }
            return FileManager.default.fileExists(
                atPath: storageDirectory.appendingPathComponent(filename).path
            )
        }
    }

    private func persist() {
        do {
            try FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            let data = try encoder.encode(entries)
            try data.write(to: historyFile, options: .atomic)
        } catch {
            // History is best effort; a read-only support directory must not
            // break copying or the shelf itself.
        }
    }

    // MARK: - Helpers

    static func imageURL(for filename: String) -> URL {
        defaultStorageDirectory.appendingPathComponent(filename)
    }

    private static var defaultStorageDirectory: URL {
        let appSupport =
            FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("Raf/Clipboard", isDirectory: true)
    }

    private static let filenameFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()

    private static func fingerprint(kind: ClipboardEntryKind, value: String) -> String {
        let digest = SHA256.hash(data: Data(value.utf8))
        return kind.rawValue + ":" + digest.map { String(format: "%02x", $0) }.joined()
    }

    private static func pngData(for image: NSImage) -> Data? {
        guard
            let tiff = image.tiffRepresentation,
            let bitmap = NSBitmapImageRep(data: tiff)
        else {
            return nil
        }
        return bitmap.representation(using: .png, properties: [:])
    }

    private static func fileURLs(on pasteboard: NSPasteboard) -> [URL] {
        let objects =
            pasteboard.readObjects(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]
            ) ?? []

        return objects.compactMap { object in
            if let url = object as? URL { return url }
            if let url = object as? NSURL { return url as URL }
            return nil
        }
    }

    static func byteCountText(_ bytes: Int) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }
}
