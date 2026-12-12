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

    @Test("Closed-island personalization defaults")
    @MainActor
    func closedIslandDefaults() {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = ShelfModel(defaults: defaults)
        #expect(model.closedIslandLayoutMode == .auto)
        #expect(!model.hasCompletedOnboarding)
        var expectedGeometry = ShelfLayout.autoClosedIslandGeometry(compactSize: model.compactSize)
        expectedGeometry.islandHeight = max(model.compactSize.height, model.topInset)
        #expect(model.closedIslandGeometry == expectedGeometry)
        #expect(model.closedWingWidth == 54)
        #expect(model.closedWingPadding == 0)
        #expect(model.closedWidgetSpacing == 8)
        #expect(model.closedIslandHeight == 0)
        #expect(model.batteryLowThreshold == 20)
        #expect(model.batteryOnlyWhenChargingOrLow)
        #expect(model.batteryShowPercentText)
        #expect(model.calendarLookaheadMinutes == 120)
        #expect(!model.closedActivitiesCanOpenPeek)
        #expect(model.closedWidgetOrder == ClosedIslandWidget.defaultOrder)
        #expect(model.closedWidgetsEnabled == Set(ClosedIslandWidget.allCases))
        #expect(model.closedWing(for: .items) == .left)
        #expect(model.closedWing(for: .timer) == .right)
        #expect(model.closedWing(for: .music) == .right)
        #expect(model.closedWing(for: .calendar) == .right)
        #expect(model.closedWing(for: .battery) == .right)
    }

    @Test("Battery only shows while charging or at/below the threshold by default")
    @MainActor
    func closedBatteryVisibility() {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = ShelfModel(defaults: defaults)
        #expect(model.shouldShowClosedBattery(percent: 80, isCharging: true))
        #expect(model.shouldShowClosedBattery(percent: 20, isCharging: false))
        #expect(model.shouldShowClosedBattery(percent: 15, isCharging: false))
        #expect(!model.shouldShowClosedBattery(percent: 50, isCharging: false))
        #expect(!model.shouldShowClosedBattery(percent: nil, isCharging: true))

        model.setBatteryOnlyWhenChargingOrLow(false)
        #expect(model.shouldShowClosedBattery(percent: 50, isCharging: false))
        #expect(!model.shouldShowClosedBattery(percent: nil, isCharging: false))
    }

    @Test("Closed widgets respect wing, order, enablement, and activity gating")
    @MainActor
    func closedWidgetsFiltering() {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = ShelfModel(defaults: defaults)

        // Without activities allowed, only the timer shows on the right wing.
        let gated = model.closedWidgets(
            on: .right,
            hasItems: false,
            hasTimer: true,
            hasMusic: false,
            hasCalendar: true,
            batteryPercent: 15,
            isCharging: false,
            includeActivities: false
        )
        #expect(gated == [.timer])

        // With activities, calendar and low battery join in priority order.
        let open = model.closedWidgets(
            on: .right,
            hasItems: false,
            hasTimer: true,
            hasMusic: false,
            hasCalendar: true,
            batteryPercent: 15,
            isCharging: false,
            includeActivities: true
        )
        #expect(open == [.timer, .calendar, .battery])

        let left = model.closedWidgets(
            on: .left,
            hasItems: true,
            hasTimer: true,
            hasMusic: false,
            hasCalendar: true,
            batteryPercent: 15,
            isCharging: false,
            includeActivities: true
        )
        #expect(left == [.items])

        // Disabling a widget removes it even when it has content.
        model.setClosedWidgetEnabled(.timer, enabled: false)
        let disabled = model.closedWidgets(
            on: .right,
            hasItems: false,
            hasTimer: true,
            hasMusic: false,
            hasCalendar: true,
            batteryPercent: 15,
            isCharging: false,
            includeActivities: true
        )
        #expect(disabled == [.calendar, .battery])
        #expect(!model.isClosedWidgetEnabled(.timer))
    }

    @Test("Closed widget order and wing can be customized and settings are clamped")
    @MainActor
    func closedWidgetCustomization() {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = ShelfModel(defaults: defaults)

        model.moveClosedWidget(.battery, by: -1)
        #expect(model.closedWidgetOrder.firstIndex(of: .battery) != nil)
        #expect(model.closedWidgetOrder.count == ClosedIslandWidget.allCases.count)

        model.setClosedWidgetWing(.battery, wing: .left)
        #expect(model.closedWing(for: .battery) == .left)

        model.setClosedWingWidth(10)
        #expect(model.closedWingWidth == 10)
        model.setClosedWingWidth(-5)
        #expect(model.closedWingWidth == 0)
        model.setClosedWingWidth(500)
        #expect(model.closedWingWidth == 160)

        model.setBatteryLowThreshold(200)
        #expect(model.batteryLowThreshold == 90)

        model.setCalendarLookaheadMinutes(5)
        #expect(model.calendarLookaheadMinutes == 15)

        model.setClosedWingPadding(100)
        #expect(model.closedWingPadding == 28)
        model.setClosedWidgetSpacing(-1)
        #expect(model.closedWidgetSpacing == 0)
        model.setClosedIslandHeight(200)
        #expect(model.closedIslandHeight == 96)
        // In auto mode the stored height is ignored: the notch height wins.
        #expect(model.closedDisplayHeight(compactHeight: 37) == 37)

        // Switching to custom seeds the fields from the automatic values,
        // discarding the previously stored manual ones.
        model.setClosedIslandLayoutMode(.custom)
        #expect(model.closedIslandHeight == Int(max(model.compactSize.height, model.topInset).rounded()))
        #expect(
            model.closedIslandGeometry.wingWidth
                == ShelfLayout.autoClosedIslandGeometry(compactSize: model.compactSize).wingWidth
        )

        model.setClosedIslandHeight(200)
        #expect(model.closedIslandHeight == 96)
        #expect(model.closedDisplayHeight(compactHeight: 37) == 96)
        model.setClosedIslandHeight(20)
        #expect(model.closedDisplayHeight(compactHeight: 37) == 37)
        model.setClosedIslandHeight(0)
        #expect(model.closedDisplayHeight(compactHeight: 37) == 37)
    }

    @Test("Layout mode and onboarding completion persist; manual layout implies custom")
    @MainActor
    func layoutModeAndOnboardingPersistence() {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = ShelfModel(defaults: defaults)
        #expect(model.closedIslandLayoutMode == .auto)
        #expect(!model.hasCompletedOnboarding)

        model.setClosedWingWidth(20)
        model.setClosedIslandLayoutMode(.custom)
        // Seeded from auto values, not the previously stored 20.
        #expect(
            model.closedIslandGeometry.wingWidth
                == ShelfLayout.autoClosedIslandGeometry(compactSize: model.compactSize).wingWidth
        )
        model.setClosedWingWidth(20)
        model.completeOnboarding()
        #expect(model.closedIslandGeometry.wingWidth == 20)

        let reloaded = ShelfModel(defaults: defaults)
        #expect(reloaded.closedIslandLayoutMode == .custom)
        #expect(reloaded.hasCompletedOnboarding)
        #expect(reloaded.closedIslandGeometry.wingWidth == 20)

        // An install that hand-tuned the geometry before the mode existed
        // is inferred as custom instead of being reset to auto.
        let legacySuite = "raf.test.\(UUID().uuidString)"
        let legacyDefaults = UserDefaults(suiteName: legacySuite)!
        defer { legacyDefaults.removePersistentDomain(forName: legacySuite) }
        legacyDefaults.set(20, forKey: "raf.closedWingWidth.v1")

        let legacy = ShelfModel(defaults: legacyDefaults)
        #expect(legacy.closedIslandLayoutMode == .custom)
        #expect(legacy.closedIslandGeometry.wingWidth == 20)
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
