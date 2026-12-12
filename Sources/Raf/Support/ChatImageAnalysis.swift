import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

/// On-device analysis of an attached image, in plain text the model
/// can reason over: file facts, pixel size, dominant colors, faces
/// and barcodes/QR payloads (Vision), and OCR text. (The image
/// classifier request is deliberately not used: its first run can
/// stall for a minute fetching its model.)
/// This is what makes "what is in this picture?" answerable even
/// with a text-only model; vision-capable models additionally get
/// the image itself (see `LocalLLMClient`).
enum ChatImageAnalyzer {
    /// Full text analysis fed to the chat model for an image file.
    static func analyze(at url: URL) async -> String {
        let path = url.standardizedFileURL.path
        var lines: [String] = []
        lines.append("Image analysis of '\(url.lastPathComponent)' at \(path)")

        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let format =
            UTType(filenameExtension: url.pathExtension)?.localizedDescription
            ?? url.pathExtension.uppercased()
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "image"

        var facts: [String] = []
        facts.append("\(format) (\(mime))")
        if let pixelSize = pixelSize(at: url) {
            facts.append("\(pixelSize.width)×\(pixelSize.height) pixels")
        }
        if size > 0 {
            facts.append(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
        }
        if let modified = attributes?[.modificationDate] as? Date {
            facts.append("modified \(toolDate(modified))")
        }
        lines.append("File: " + facts.joined(separator: ", "))

        guard let cgImage = loadImage(at: url) else {
            lines.append("The file could not be decoded as an image.")
            return lines.joined(separator: "\n")
        }

        let vision = await Task.detached(priority: .userInitiated) {
            VisionAnalysis(
                ocrText: ocrText(in: cgImage),
                barcodes: barcodes(in: cgImage),
                faceCount: faceCount(in: cgImage))
        }.value

        if let colors = dominantColors(in: cgImage), !colors.isEmpty {
            lines.append(
                "Dominant colors: "
                    + colors.map { "\($0.hex) (\($0.sharePercent)%)" }.joined(separator: ", "))
        }
        if vision.faceCount > 0 {
            lines.append("Faces detected: \(vision.faceCount)")
        }
        if !vision.barcodes.isEmpty {
            lines.append("Barcodes/QR codes found: " + vision.barcodes.joined(separator: "; "))
        }
        if vision.ocrText.isEmpty {
            lines.append("OCR text: (no readable text found in the image)")
        } else {
            lines.append("OCR text read from the image (machine recognition — may contain errors):")
            lines.append(vision.ocrText)
        }
        return lines.joined(separator: "\n")
    }

    /// Pixel dimensions of an image file, if ImageIO can read them.
    static func pixelSize(at url: URL) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
            let width = properties[kCGImagePropertyPixelWidth as String] as? NSNumber,
            let height = properties[kCGImagePropertyPixelHeight as String] as? NSNumber
        else { return nil }
        return (width.intValue, height.intValue)
    }

    static func isImageFile(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ["png", "jpg", "jpeg", "heic", "heif", "tiff", "tif", "gif", "webp", "bmp", "ico", "avif"]
            .contains(ext)
        {
            return true
        }
        return UTType(filenameExtension: ext)?.conforms(to: .image) == true
    }

    // MARK: - Loading

    /// The image decoded (and capped at 2000px) for Vision requests.
    private static func loadImage(at url: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2000,
        ]
        if let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) {
            return thumbnail
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    // MARK: - Vision passes (each isolated: one failing must not lose the rest)

    private struct VisionAnalysis {
        var ocrText: String
        var barcodes: [String]
        var faceCount: Int
    }

    private static func perform(_ requests: [VNRequest], on image: CGImage) {
        let handler = VNImageRequestHandler(cgImage: image)
        try? handler.perform(requests)
    }

    private static func ocrText(in image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US", "tr-TR"]
        request.usesLanguageCorrection = true
        perform([request], on: image)
        return (request.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func barcodes(in image: CGImage) -> [String] {
        let request = VNDetectBarcodesRequest()
        perform([request], on: image)
        return (request.results ?? []).compactMap { observation in
            guard let payload = observation.payloadStringValue, !payload.isEmpty else { return nil }
            return "\(observation.symbology.rawValue): \(payload)"
        }
    }

    private static func faceCount(in image: CGImage) -> Int {
        let request = VNDetectFaceRectanglesRequest()
        perform([request], on: image)
        return request.results?.count ?? 0
    }

    // MARK: - Colors

    private struct ColorShare {
        var hex: String
        var sharePercent: Int
    }

    /// Most common colors of a heavily downscaled copy, quantized to
    /// 16 levels per channel, ignoring (near-)transparent pixels.
    private static func dominantColors(in image: CGImage) -> [ColorShare]? {
        let edge = 48
        guard
            let context = CGContext(
                data: nil, width: edge, height: edge, bitsPerComponent: 8,
                bytesPerRow: edge * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: edge, height: edge))
        guard let data = context.data else { return nil }
        let pixels = data.bindMemory(to: UInt8.self, capacity: edge * edge * 4)

        struct Bucket {
            var count = 0
            var red = 0, green = 0, blue = 0
        }
        var buckets: [Int: Bucket] = [:]
        var sampled = 0
        for index in stride(from: 0, to: edge * edge * 4, by: 4) {
            let alpha = pixels[index + 3]
            guard alpha > 128 else { continue }
            let r = Int(pixels[index])
            let g = Int(pixels[index + 1])
            let b = Int(pixels[index + 2])
            let key = (r >> 4) << 16 | (g >> 4) << 8 | (b >> 4)
            var bucket = buckets[key] ?? Bucket()
            bucket.count += 1
            bucket.red += r
            bucket.green += g
            bucket.blue += b
            buckets[key] = bucket
            sampled += 1
        }
        guard sampled > 0 else { return nil }
        return buckets.values
            .sorted { $0.count > $1.count }
            .prefix(5)
            .map { bucket in
                ColorShare(
                    hex: String(
                        format: "#%02X%02X%02X",
                        bucket.red / bucket.count, bucket.green / bucket.count,
                        bucket.blue / bucket.count),
                    sharePercent: Int((Double(bucket.count) / Double(sampled) * 100).rounded()))
            }
    }

    private static func toolDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }
}
