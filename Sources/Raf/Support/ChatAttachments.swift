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

    var name: String { url.lastPathComponent }

    var isImage: Bool {
        url.pathExtension.lowercased().isImageFileExtension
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

        if let type = UTType(filenameExtension: pathExtension), type.conforms(to: .text) {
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
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index), let text = page.string else { continue }
            parts.append(text)
            if parts.joined().count >= maximumCharacters { break }
        }
        return truncated(parts.joined(separator: "\n"))
    }

    private static func truncated(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maximumCharacters else { return trimmed }
        return String(trimmed.prefix(maximumCharacters))
    }
}
