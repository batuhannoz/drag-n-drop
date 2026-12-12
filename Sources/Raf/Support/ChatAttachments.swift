import AppKit
import Foundation
import PDFKit
import UniformTypeIdentifiers

/// A file attached to the next chat message. The extracted text (PDF
/// contents, OCR of an image, or the file's own text) is what the model
/// actually reads — this works identically for Apple Intelligence and
/// local LLMs, including ones without vision support.
struct ChatAttachment: Identifiable {
    let id = UUID()
    let url: URL
    var extractedText = ""
    var isExtracting = true
    /// The in-flight extraction. Shared so the send path can await the
    /// exact same work the chip spinner is showing, instead of starting
    /// a second extraction (or giving up and sending without the file).
    var extractionTask: Task<String, Never>?

    var name: String { url.lastPathComponent }

    /// Extracted text, waiting for the extraction task if it is still
    /// running. Finished attachments answer immediately.
    func resolvedText() async -> String {
        if let extractionTask {
            await extractionTask.value
        } else {
            extractedText
        }
    }

    var isImage: Bool {
        url.pathExtension.lowercased().isImageFileExtension
    }

    /// A folder attachment: the model researches it with tools instead
    /// of reading extracted text.
    var isDirectory: Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }
}

extension String {
    fileprivate var isImageFileExtension: Bool {
        ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "gif", "webp", "bmp"].contains(self)
    }
}

enum ChatAttachmentExtractor {
    /// Upper bound on extracted characters fed to the model per file.
    static let maximumCharacters = 12_000

    /// Extracts readable text from a file, truncating to `maximumCharacters`.
    /// Returns an empty string for unsupported or unreadable files.
    static func extractText(from url: URL) async -> String {
        let pathExtension = url.pathExtension.lowercased()

        if pathExtension == "pdf" {
            return await Task.detached(priority: .userInitiated) {
                extractPDFText(at: url)
            }.value
        }

        if pathExtension.isImageFileExtension {
            guard let image = NSImage(contentsOf: url) else { return "" }
            let recognized = await OCRService.recognizeText(in: image) ?? ""
            return truncated(recognized)
        }

        let isTextExtension =
            UTType(filenameExtension: pathExtension)?.conforms(to: .text) == true
            || ["md", "markdown", "rst", "txt", "log", "yml", "yaml", "toml", "ini", "env"].contains(
                pathExtension
            )
        let baseName = url.lastPathComponent.lowercased()
        let isKnownExtensionlessText =
            pathExtension.isEmpty
            && ["readme", "license", "changelog", "contributing", "authors", "makefile", "dockerfile"]
                .contains(where: { baseName.hasPrefix($0) })

        if isTextExtension || isKnownExtensionlessText {
            let contents =
                (try? String(contentsOf: url, encoding: .utf8))
                ?? (try? String(contentsOf: url, encoding: .isoLatin1))
                ?? ""
            return truncated(contents)
        }

        return ""
    }

    private static func extractPDFText(at url: URL) -> String {
        guard let document = PDFDocument(url: url) else { return "" }
        var parts: [String] = []
        var totalCharacters = 0
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index), let text = page.string else { continue }
            parts.append(text)
            totalCharacters += text.count + 1
            if totalCharacters >= maximumCharacters { break }
        }
        return truncated(parts.joined(separator: "\n"))
    }

    private static func truncated(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maximumCharacters else { return trimmed }
        return String(trimmed.prefix(maximumCharacters))
    }
}
