import AppKit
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

    @Test("Panel height accounts for optional media, timer, clipboard, and selection bars")
    func optionalBarHeights() {
        let base = ShelfLayout.panelHeight(forItemCount: 0)
        let withMedia = ShelfLayout.panelHeight(forItemCount: 0, mediaCount: 1)
        let withClipboard = ShelfLayout.panelHeight(forItemCount: 0, hasClipboard: true)
        let withAll = ShelfLayout.panelHeight(
            forItemCount: 0,
            mediaCount: 1,
            hasTimer: true,
            hasSelection: true,
            hasClipboard: true
        )

        #expect(withMedia == base + ShelfLayout.mediaBarHeight + 1)
        #expect(withClipboard == base + ShelfLayout.clipboardBarHeight + 1)
        #expect(
            withAll
                == base
                + ShelfLayout.mediaBarHeight + 1
                + ShelfLayout.timerBarHeight + 1
                + ShelfLayout.clipboardBarHeight + 1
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

    @Test("New behavior settings have the expected defaults")
    @MainActor
    func behaviorDefaults() {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = ShelfModel(defaults: defaults)
        #expect(model.showMusicWhenClosed)
        #expect(model.hideWhenFullScreen)
        #expect(model.quickPasteEnabled)
        #expect(!model.isClipboardHistoryVisible)
    }

    @Test("Clipboard history captures, deduplicates, and copies text back")
    @MainActor
    func clipboardHistory() throws {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("raf.test.\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("first value", forType: .string)

        let history = ClipboardHistoryController(storageDirectory: tempDir, pasteboard: pasteboard)
        history.captureNow()
        #expect(history.entries.count == 1)
        #expect(history.entries.first?.kind == .text)
        #expect(history.entries.first?.text == "first value")

        pasteboard.clearContents()
        pasteboard.setString("first value", forType: .string)
        history.captureNow()
        #expect(history.entries.count == 1)

        let entry = try #require(history.entries.first)
        pasteboard.clearContents()
        #expect(history.copyToPasteboard(entry))
        #expect(pasteboard.string(forType: .string) == "first value")
    }

    @Test("Pinned clipboard entries sort first and survive clear")
    @MainActor
    func pinnedClipboardEntries() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("raf.test.\(UUID().uuidString)"))
        let history = ClipboardHistoryController(storageDirectory: tempDir, pasteboard: pasteboard)

        pasteboard.clearContents()
        pasteboard.setString("alpha", forType: .string)
        history.captureNow()

        pasteboard.clearContents()
        pasteboard.setString("beta", forType: .string)
        history.captureNow()

        let alpha = try #require(history.entries.first(where: { $0.text == "alpha" }))
        history.togglePin(alpha)

        #expect(history.entries.first?.text == "alpha")
        #expect(history.entries.first?.isPinned == true)

        history.clear()

        #expect(history.entries.count == 1)
        #expect(history.entries.first?.text == "alpha")
    }

    @Test("Clipboard history persisted before pinning still decodes")
    func clipboardEntryWithoutPinDecodes() throws {
        let json = """
            [{
                "id": "\(UUID().uuidString)",
                "kind": "text",
                "createdAt": 0,
                "title": "Old",
                "subtitle": "3 bytes",
                "text": "old",
                "imageFilename": null,
                "filePaths": [],
                "fingerprint": "text:old"
            }]
            """

        let decoded = try JSONDecoder().decode([ClipboardEntry].self, from: Data(json.utf8))
        #expect(decoded.count == 1)
        #expect(decoded.first?.isPinned == false)
    }

    @Test("Pomodoro alternates focus and break with the expected durations")
    @MainActor
    func pomodoroPhases() {
        #expect(ShelfTimerController.nextPhase(after: .focus) == .breakTime)
        #expect(ShelfTimerController.nextPhase(after: .breakTime) == .focus)
        #expect(ShelfTimerController.nextPhase(after: .countdown) == .countdown)

        #expect(ShelfTimerController.durationSeconds(for: .focus) == 25 * 60)
        #expect(ShelfTimerController.durationSeconds(for: .breakTime) == 5 * 60)
        #expect(ShelfTimerController.durationSeconds(for: .countdown) == 0)

        let timer = ShelfTimerController()
        timer.startPomodoro()

        #expect(timer.phase == .focus)
        #expect(timer.isPomodoro)
        #expect(timer.isRunning)
        #expect(timer.remainingSeconds == 25 * 60)
        #expect(timer.totalSeconds == 25 * 60)
        #expect(timer.pomodoroRound == 1)

        timer.reset()
        #expect(timer.phase == .countdown)
        #expect(!timer.isActive)
    }

    @Test("Update versions compare component by component")
    func updateVersionComparison() {
        #expect(UpdateChecker.normalized("v1.10.0") == "1.10.0")
        #expect(UpdateChecker.normalized("1.3.0") == "1.3.0")
        #expect(UpdateChecker.isNewer("1.10.0", than: "1.9.9"))
        #expect(UpdateChecker.isNewer("1.3.1", than: "1.3.0"))
        #expect(!UpdateChecker.isNewer("1.3.0", than: "1.3.0"))
        #expect(!UpdateChecker.isNewer("1.2.9", than: "1.3.0"))
    }
}
