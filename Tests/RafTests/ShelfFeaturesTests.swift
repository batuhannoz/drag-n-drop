import CoreGraphics
import Foundation
import Testing

@testable import Raf

@Suite("Shelf features")
struct ShelfFeaturesTests {
    @Test("Timer formats minutes and seconds with leading zeros")
    func timerFormatting() {
        #expect(ShelfTimerController.format(seconds: 0) == "00:00")
        #expect(ShelfTimerController.format(seconds: 65) == "01:05")
        #expect(ShelfTimerController.format(seconds: 1500) == "25:00")
    }

    @Test("Panel height accounts for optional media, timer, and selection bars")
    func optionalBarHeights() {
        let base = ShelfLayout.panelHeight(forItemCount: 0)
        let withMedia = ShelfLayout.panelHeight(forItemCount: 0, mediaCount: 1)
        let withAll = ShelfLayout.panelHeight(
            forItemCount: 0,
            mediaCount: 1,
            hasTimer: true,
            hasSelection: true
        )

        #expect(withMedia == base + ShelfLayout.mediaBarHeight + 1)
        #expect(
            withAll
                == base
                + ShelfLayout.mediaBarHeight + 1
                + ShelfLayout.timerBarHeight + 1
                + ShelfLayout.selectionBarHeight + 1
        )
    }

    @Test("Pinned items survive shelf clear")
    @MainActor
    func pinnedItemsSurviveClear() throws {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileA = tempDir.appendingPathComponent("a.txt")
        let fileB = tempDir.appendingPathComponent("b.txt")
        try "a".write(to: fileA, atomically: true, encoding: .utf8)
        try "b".write(to: fileB, atomically: true, encoding: .utf8)

        let model = ShelfModel(defaults: defaults)
        model.add(urls: [fileA, fileB])
        #expect(model.items.count == 2)

        if let itemA = model.items.first(where: { $0.url.lastPathComponent == "a.txt" }) {
            model.togglePin(itemA)
        }

        model.clear()
        #expect(model.items.count == 1)
        #expect(model.items.first?.url.lastPathComponent == "a.txt")
        #expect(model.items.first?.isPinned == true)
    }

    @Test("Multi-selection supports single, extending, and range selection")
    @MainActor
    func multiSelection() throws {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var urls: [URL] = []
        for i in 1...3 {
            let url = tempDir.appendingPathComponent("file\(i).txt")
            try "\(i)".write(to: url, atomically: true, encoding: .utf8)
            urls.append(url)
        }

        let model = ShelfModel(defaults: defaults)
        model.add(urls: urls)
        #expect(model.items.count == 3)

        model.select(model.items[0])
        #expect(model.selectedIDs.count == 1)

        model.select(model.items[2], range: true)
        #expect(model.selectedIDs.count == 3)
        #expect(model.hasMultipleSelection)

        model.select(model.items[1], extending: true)
        #expect(model.selectedIDs.count == 2)

        model.clearSelection()
        #expect(model.selectedIDs.isEmpty)
    }
}
