import AppKit
import Foundation

/// Persists clipboard/dropped images and text snippets as real files so they
/// behave like native shelf items (Quick Look, drag-out, AirDrop, ZIP), and
/// creates ZIP archives from selected shelf items.
enum SnippetStore {
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter
    }()

    static var snippetsDirectory: URL {
        let appSupport =
            FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            ).first ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Raf/Snippets", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static var archivesDirectory: URL {
        let caches =
            FileManager.default.urls(
                for: .cachesDirectory,
                in: .userDomainMask
            ).first ?? FileManager.default.temporaryDirectory
        let dir = caches.appendingPathComponent("Raf/Archives", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func saveImage(_ image: NSImage) -> URL? {
        guard
            let tiffData = image.tiffRepresentation,
            let bitmap = NSBitmapImageRep(data: tiffData),
            let pngData = bitmap.representation(using: .png, properties: [:])
        else {
            return nil
        }

        let filename = "Image-\(formatter.string(from: Date())).png"
        let url = snippetsDirectory.appendingPathComponent(filename)

        do {
            try pngData.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    static func saveText(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let filename = "Note-\(formatter.string(from: Date())).txt"
        let url = snippetsDirectory.appendingPathComponent(filename)

        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    /// A small text file the island cat "brings" to the shelf as a gift.
    static func saveCatGift(message: String) -> URL? {
        let filename = "CatGift-\(formatter.string(from: Date())).txt"
        let url = snippetsDirectory.appendingPathComponent(filename)

        do {
            try message.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }

    static func createZipArchive(from urls: [URL]) -> URL? {
        guard !urls.isEmpty else { return nil }

        let stagingDir = archivesDirectory.appendingPathComponent(
            "stage-\(UUID().uuidString)",
            isDirectory: true
        )
        let archiveURL = archivesDirectory.appendingPathComponent(
            "Raf-Archive-\(formatter.string(from: Date())).zip"
        )

        do {
            try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: stagingDir) }

            for url in urls {
                var target = stagingDir.appendingPathComponent(url.lastPathComponent)
                var suffix = 2
                while FileManager.default.fileExists(atPath: target.path) {
                    let stem = url.deletingPathExtension().lastPathComponent
                    let ext = url.pathExtension
                    let renamed = ext.isEmpty ? "\(stem) \(suffix)" : "\(stem) \(suffix).\(ext)"
                    target = stagingDir.appendingPathComponent(renamed)
                    suffix += 1
                }
                try FileManager.default.copyItem(at: url, to: target)
            }

            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            process.arguments = ["-c", "-k", "--sequesterRsrc", stagingDir.path, archiveURL.path]
            try process.run()
            process.waitUntilExit()

            guard process.terminationStatus == 0,
                FileManager.default.fileExists(atPath: archiveURL.path)
            else {
                return nil
            }

            return archiveURL
        } catch {
            return nil
        }
    }
}
