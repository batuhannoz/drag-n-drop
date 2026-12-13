import AppKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// One slice of the drag action ring: a file operation offered for
/// the dragged items, chosen by pointing at its slice and letting go.
enum DropRingAction: CaseIterable, Equatable {
    case zip
    case unzip
    case unlockPDF
    case splitPDF
    case rotatePDF
    case pdfToImages
    case toPDF
    case toJPEG
    case toPNG
    case toHEIC
    case resizeHalf
    case upscale2x
    case compressImage
    case removeEXIF

    var symbol: String {
        switch self {
        case .zip: return "doc.zipper"
        case .unzip: return "archivebox"
        case .unlockPDF: return "lock.open"
        case .splitPDF: return "doc.on.doc"
        case .rotatePDF: return "rotate.right"
        case .pdfToImages: return "photo.on.rectangle.angled"
        case .toPDF: return "doc.text"
        case .toJPEG, .toPNG, .toHEIC: return "photo"
        case .resizeHalf: return "arrow.down.right.and.arrow.up.left"
        case .upscale2x: return "arrow.up.left.and.arrow.down.right"
        case .compressImage: return "arrow.down.to.line.compact"
        case .removeEXIF: return "eraser"
        }
    }
}

extension AppStrings {
    func dropRingTitle(_ action: DropRingAction) -> String {
        let turkish = language == .turkish
        switch action {
        case .zip: return turkish ? "ZIP'le" : "Zip"
        case .unzip: return turkish ? "Arşivi aç" : "Extract"
        case .unlockPDF: return turkish ? "Kilidi kaldır" : "Unlock"
        case .splitPDF: return turkish ? "Sayfaları ayır" : "Split pages"
        case .rotatePDF: return turkish ? "90° döndür" : "Rotate 90°"
        case .pdfToImages: return turkish ? "Sayfalar → PNG" : "Pages → PNG"
        case .toPDF: return turkish ? "PDF yap" : "Make PDF"
        case .toJPEG: return "JPG"
        case .toPNG: return "PNG"
        case .toHEIC: return "HEIC"
        case .resizeHalf: return turkish ? "%50 küçült" : "50% smaller"
        case .upscale2x: return turkish ? "2× büyüt" : "Upscale 2×"
        case .compressImage: return turkish ? "Sıkıştır" : "Compress"
        case .removeEXIF: return turkish ? "EXIF temizle" : "Strip EXIF"
        }
    }
}

/// The ring's brain: which actions make sense for the dragged items,
/// and running them locally with system frameworks only. Results are
/// written next to the originals (never overwriting) and handed back
/// to the caller to add to the shelf.
enum FileDropActions {
    enum Failure: Error {
        case unsupported
        case unreadable
        case failed
    }

    private static let archiveExtensions: Set<String> = [
        "zip", "tar", "gz", "bz2", "xz", "7z", "rar", "tgz",
    ]
    private static let imageExtensions: Set<String> = [
        "jpg", "jpeg", "png", "gif", "tiff", "tif", "bmp", "heic", "heif", "webp", "avif",
    ]
    private static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "rtf", "html", "htm", "log",
    ]

    static func isImage(_ url: URL) -> Bool {
        if imageExtensions.contains(url.pathExtension.lowercased()) { return true }
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return type.conforms(to: .image)
    }

    static func isPDF(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "pdf"
    }

    /// Priority-ordered actions for these items (the ring shows at
    /// most 8 slices). Dropping without picking a slice still adds
    /// the items to the shelf, so this list is purely additive.
    static func actions(for urls: [URL]) -> [DropRingAction] {
        guard let first = urls.first else { return [] }
        let ext = first.pathExtension.lowercased()
        let fm = FileManager.default
        let isDir = (try? first.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
        _ = fm

        var list: [DropRingAction] = []

        if archiveExtensions.contains(ext), urls.count == 1, !isDir {
            list = [.unzip, .zip]
        } else if isPDF(first) {
            list = [.unlockPDF, .splitPDF, .rotatePDF, .pdfToImages, .toPDF, .zip]
        } else if isImage(first) {
            let format: DropRingAction? =
                switch ext {
                case "jpg", "jpeg": .toJPEG
                case "png": .toPNG
                case "heic", "heif": .toHEIC
                default: nil
                }
            for candidate in [DropRingAction.toJPEG, .toPNG, .toHEIC] where candidate != format {
                list.append(candidate)
            }
            list += [.resizeHalf, .upscale2x, .compressImage, .toPDF, .removeEXIF, .zip]
        } else if textExtensions.contains(ext) {
            list = [.toPDF, .zip]
        } else if urls.count > 1 || isDir {
            if urls.contains(where: { isImage($0) || isPDF($0) }) {
                list.append(.toPDF)
            }
            list.append(.zip)
        } else {
            list = [.zip]
        }

        return Array(list.prefix(8))
    }

    /// Runs an action off the main actor; returns the output URLs
    /// (files, or folders for split/extract/page-images). The one
    /// AppKit-text-layout case (a single text file to PDF) hops to
    /// the main actor with a plain `await` instead.
    static func perform(_ action: DropRingAction, urls: [URL]) async throws -> [URL] {
        if action == .toPDF, urls.count == 1, let first = urls.first,
            isTextual(first), !isImage(first), !isPDF(first)
        {
            let attributed = try attributedText(at: first)
            let data = try await paginatedPDFData(attributed: attributed)
            let dest = uniqueURL(nextTo: first, ext: "pdf")
            try data.write(to: dest)
            return [dest]
        }
        return try await Task.detached(priority: .userInitiated) {
            try performSync(action, urls: urls)
        }.value
    }

    // MARK: - Dispatch

    private static func performSync(_ action: DropRingAction, urls: [URL]) throws -> [URL] {
        switch action {
        case .zip:
            return [try zip(urls)]
        case .unzip:
            return [try unzip(urls[0])]
        case .unlockPDF:
            return [try unlockPDF(urls[0])]
        case .splitPDF:
            return try splitPDF(urls[0])
        case .rotatePDF:
            return [try rotatePDF(urls[0])]
        case .pdfToImages:
            return [try pdfToImages(urls[0])]
        case .toPDF:
            return [try toPDF(urls)]
        case .toJPEG:
            return try convertImages(urls, utType: .jpeg, ext: "jpg", suffix: "", quality: 0.9)
        case .toPNG:
            return try convertImages(urls, utType: .png, ext: "png", suffix: "", quality: nil)
        case .toHEIC:
            return try convertImages(urls, utType: .heic, ext: "heic", suffix: "", quality: 0.9)
        case .resizeHalf:
            return try transformImages(urls, scale: 0.5, suffix: "_50", sameFormat: true)
        case .upscale2x:
            return try transformImages(urls, scale: 2, suffix: "_2x", sameFormat: true)
        case .compressImage:
            return try convertImages(
                urls, utType: .jpeg, ext: "jpg", suffix: "_compressed", quality: 0.62, maxDimension: 1920)
        case .removeEXIF:
            return try stripEXIF(urls)
        }
    }

    // MARK: - Naming

    /// First free `stem<suffix>[_n].ext` next to the source.
    private static func uniqueURL(
        nextTo source: URL, suffix: String = "", ext: String? = nil
    ) -> URL {
        let dir = source.deletingLastPathComponent()
        let stem = source.deletingPathExtension().lastPathComponent
        let ext = ext ?? source.pathExtension
        var candidate = dir.appendingPathComponent("\(stem)\(suffix).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = dir.appendingPathComponent("\(stem)\(suffix)_\(n).\(ext)")
            n += 1
        }
        return candidate
    }

    private static func runDitto(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.failed }
    }

    // MARK: - Archives

    private static func zip(_ urls: [URL]) throws -> URL {
        guard !urls.isEmpty else { throw Failure.unsupported }

        if urls.count == 1, let only = urls.first {
            let dest = uniqueURL(nextTo: only, ext: "zip")
            try runDitto(["-c", "-k", "--keepParent", only.path, dest.path])
            return dest
        }

        // Multiple items: stage them together (like the shelf's own
        // zipSelected) so the archive holds them side by side.
        let staging = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-ring-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: staging) }
        for url in urls {
            var target = staging.appendingPathComponent(url.lastPathComponent)
            var n = 2
            while FileManager.default.fileExists(atPath: target.path) {
                let stem = url.deletingPathExtension().lastPathComponent
                let ext = url.pathExtension
                let name = ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"
                target = staging.appendingPathComponent(name)
                n += 1
            }
            try FileManager.default.copyItem(at: url, to: target)
        }
        let dest = uniqueURL(nextTo: urls[0], suffix: "_archive", ext: "zip")
        try runDitto(["-c", "-k", "--sequesterRsrc", staging.path, dest.path])
        return dest
    }

    private static func unzip(_ archive: URL) throws -> URL {
        var folder = uniqueURL(nextTo: archive, suffix: "_extracted", ext: "")
        folder = folder.deletingPathExtension()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try runDitto(["-x", "-k", archive.path, folder.path])
        return folder
    }

    // MARK: - PDF tools

    private static func loadPDF(_ url: URL) throws -> PDFDocument {
        guard let doc = PDFDocument(url: url) else { throw Failure.unreadable }
        return doc
    }

    private static func unlockPDF(_ url: URL) throws -> URL {
        let doc = try loadPDF(url)
        if doc.isLocked {
            // Restricted PDFs usually carry an owner password with
            // an EMPTY user password — those open fine with "" and
            // their pages can be rebuilt without the restrictions.
            // A real user password cannot be bypassed.
            guard doc.unlock(withPassword: "") else { throw Failure.failed }
        }
        // Rebuild into a fresh document: print/copy restrictions live
        // in the document dictionary and are not carried over.
        let fresh = PDFDocument()
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            fresh.insert(page, at: fresh.pageCount)
        }
        guard fresh.pageCount > 0 else { throw Failure.failed }
        let dest = uniqueURL(nextTo: url, suffix: "_unlocked")
        if fresh.write(to: dest) {
            return dest
        }
        // Fallback for documents whose page transfer makes
        // write(to:) refuse: serialize and write the bytes.
        guard let data = fresh.dataRepresentation(), !data.isEmpty else { throw Failure.failed }
        try data.write(to: dest)
        return dest
    }

    private static func splitPDF(_ url: URL) throws -> [URL] {
        let doc = try loadPDF(url)
        let folder = uniqueURL(nextTo: url, suffix: "_pages", ext: "").deletingPathExtension()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let width = max(2, String(doc.pageCount).count)
        var outputs: [URL] = []
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            let single = PDFDocument()
            single.insert(page, at: 0)
            let name = "page-\(String(format: "%0\(width)d", i + 1)).pdf"
            let dest = folder.appendingPathComponent(name)
            guard single.write(to: dest) else { throw Failure.failed }
            outputs.append(dest)
        }
        return outputs.isEmpty ? [folder] : outputs
    }

    private static func rotatePDF(_ url: URL) throws -> URL {
        let doc = try loadPDF(url)
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            page.rotation = (page.rotation + 90) % 360
        }
        let dest = uniqueURL(nextTo: url, suffix: "_rotated")
        guard doc.write(to: dest) else { throw Failure.failed }
        return dest
    }

    private static func pdfToImages(_ url: URL) throws -> URL {
        let doc = try loadPDF(url)
        let folder = uniqueURL(nextTo: url, suffix: "_images", ext: "").deletingPathExtension()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let width = max(2, String(doc.pageCount).count)
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            let bounds = page.bounds(for: .mediaBox)
            let scale = bounds.width > 0 ? 1700 / bounds.width : 2
            let size = NSSize(width: max(1, bounds.width * scale), height: max(1, bounds.height * scale))
            let image = page.thumbnail(of: size, for: .mediaBox)
            guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
            let name = "page-\(String(format: "%0\(width)d", i + 1)).png"
            let dest = folder.appendingPathComponent(name)
            try writeCGImage(cg, to: dest, utType: .png, quality: nil, properties: nil)
        }
        return folder
    }

    // MARK: - PDF creation

    private static func toPDF(_ urls: [URL]) throws -> URL {
        let convertible = urls.filter { isImage($0) || isPDF($0) || isTextual($0) }
        guard !convertible.isEmpty else { throw Failure.unsupported }
        let first = convertible[0]

        // (A single text file to PDF is handled in `perform`, where
        // the AppKit text layout can await the main actor.)
        let doc = PDFDocument()
        for url in convertible {
            if isPDF(url) {
                let source = try loadPDF(url)
                for i in 0..<source.pageCount {
                    if let page = source.page(at: i) { doc.insert(page, at: doc.pageCount) }
                }
            } else if isImage(url) {
                guard let image = NSImage(contentsOf: url),
                    let page = PDFPage(image: image)
                else { continue }
                doc.insert(page, at: doc.pageCount)
            }
        }
        guard doc.pageCount > 0 else { throw Failure.unsupported }
        let dest = uniqueURL(nextTo: first, suffix: urls.count > 1 ? "_merged" : "", ext: "pdf")
        guard doc.write(to: dest) else { throw Failure.failed }
        return dest
    }

    private static func isTextual(_ url: URL) -> Bool {
        textExtensions.contains(url.pathExtension.lowercased())
    }

    private static func attributedText(at url: URL) throws -> NSAttributedString {
        let ext = url.pathExtension.lowercased()
        let font = NSFont.systemFont(ofSize: 12)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        switch ext {
        case "rtf":
            let data = try Data(contentsOf: url)
            guard
                let attr = NSAttributedString(
                    rtf: data, documentAttributes: nil
                )
            else { throw Failure.unreadable }
            return attr
        case "html", "htm":
            let data = try Data(contentsOf: url)
            guard
                let attr = NSAttributedString(
                    html: data, documentAttributes: nil
                )
            else { throw Failure.unreadable }
            return attr
        default:
            let text = try String(contentsOf: url, encoding: .utf8)
            return NSAttributedString(string: text, attributes: attrs)
        }
    }

    @MainActor
    private static func paginatedPDFData(attributed: NSAttributedString) throws -> Data {
        var pageRect = CGRect(x: 0, y: 0, width: 612, height: 792)
        let inset: CGFloat = 54
        let bounds = pageRect.insetBy(dx: inset, dy: inset)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
            let context = CGContext(consumer: consumer, mediaBox: &pageRect, nil)
        else { throw Failure.failed }

        let storage = NSTextStorage(attributedString: attributed)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)

        var location = 0
        while location < storage.length {
            context.beginPDFPage(nil)
            let container = NSTextContainer(size: bounds.size)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            let glyphRange = layout.glyphRange(for: container)
            layout.drawBackground(forGlyphRange: glyphRange, at: bounds.origin)
            layout.drawGlyphs(forGlyphRange: glyphRange, at: bounds.origin)
            context.endPDFPage()
            location += glyphRange.length
            if glyphRange.location + glyphRange.length >= storage.length { break }
        }
        context.closePDF()
        return data as Data
    }

    // MARK: - Images

    private static func loadCGImage(at url: URL) throws -> (CGImage, UTType) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
            let rawType = CGImageSourceGetType(source),
            let type = UTType(rawType as String)
        else { throw Failure.unreadable }
        return (image, type)
    }

    private static func writeCGImage(
        _ image: CGImage, to dest: URL, utType: UTType, quality: Double?,
        properties: [CFString: Any]?
    ) throws {
        guard
            let destination = CGImageDestinationCreateWithURL(
                dest as CFURL, utType.identifier as CFString, 1, nil
            )
        else { throw Failure.failed }
        var props = properties ?? [:]
        if let quality {
            props[kCGImageDestinationLossyCompressionQuality] = quality
        }
        CGImageDestinationAddImage(destination, image, props as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.failed }
    }

    private static func scaled(_ image: CGImage, scale: CGFloat) throws -> CGImage {
        let maxSide: CGFloat = 8000
        var width = CGFloat(image.width) * scale
        var height = CGFloat(image.height) * scale
        let longest = max(width, height)
        if longest > maxSide {
            let shrink = maxSide / longest
            width *= shrink
            height *= shrink
        }
        guard
            let context = CGContext(
                data: nil, width: Int(width.rounded()), height: Int(height.rounded()),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { throw Failure.failed }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage() else { throw Failure.failed }
        return scaled
    }

    private static func convertImages(
        _ urls: [URL], utType: UTType, ext: String, suffix: String,
        quality: Double?, maxDimension: CGFloat? = nil
    ) throws -> [URL] {
        let images = urls.filter(isImage)
        guard !images.isEmpty else { throw Failure.unsupported }
        var outputs: [URL] = []
        for url in images {
            var (image, _) = try loadCGImage(at: url)
            if let maxDimension {
                let longest = max(image.width, image.height)
                if CGFloat(longest) > maxDimension {
                    image = try scaled(image, scale: maxDimension / CGFloat(longest))
                }
            }
            let dest = uniqueURL(nextTo: url, suffix: suffix, ext: ext)
            try writeCGImage(image, to: dest, utType: utType, quality: quality, properties: nil)
            outputs.append(dest)
        }
        return outputs
    }

    private static func transformImages(
        _ urls: [URL], scale: CGFloat, suffix: String, sameFormat: Bool
    ) throws -> [URL] {
        let images = urls.filter(isImage)
        guard !images.isEmpty else { throw Failure.unsupported }
        var outputs: [URL] = []
        for url in images {
            let (image, type) = try loadCGImage(at: url)
            let scaledImage = try scaled(image, scale: scale)
            let dest = uniqueURL(nextTo: url, suffix: suffix)
            let targetType = sameFormat ? type : UTType.jpeg
            try writeCGImage(
                scaledImage, to: dest, utType: targetType,
                quality: targetType.conforms(to: .jpeg) ? 0.9 : nil, properties: nil
            )
            outputs.append(dest)
        }
        return outputs
    }

    private static func stripEXIF(_ urls: [URL]) throws -> [URL] {
        let images = urls.filter(isImage)
        guard !images.isEmpty else { throw Failure.unsupported }
        var outputs: [URL] = []
        for url in images {
            let (image, type) = try loadCGImage(at: url)
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                let meta = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                let orientation = meta[kCGImagePropertyOrientation]
            else { throw Failure.unreadable }
            let dest = uniqueURL(nextTo: url, suffix: "_clean")
            try writeCGImage(
                image, to: dest, utType: type, quality: nil,
                properties: [kCGImagePropertyOrientation: orientation]
            )
            outputs.append(dest)
        }
        return outputs
    }
}
