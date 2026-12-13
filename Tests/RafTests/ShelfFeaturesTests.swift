import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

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

    @Test("Undo restores removed items at their original positions")
    @MainActor
    func undoRestoresRemovals() throws {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        var urls: [URL] = []
        for name in ["one.txt", "two.txt", "three.txt"] {
            let url = tempDir.appendingPathComponent(name)
            try name.write(to: url, atomically: true, encoding: .utf8)
            urls.append(url)
        }

        let model = ShelfModel(defaults: defaults)
        model.add(urls: urls)
        // Insertion puts the batch at the front in argument order.
        #expect(model.items.map(\.name) == ["one.txt", "two.txt", "three.txt"])

        let middle = model.items[1]
        model.remove(middle)
        #expect(model.items.map(\.name) == ["one.txt", "three.txt"])
        #expect(model.canUndoRemoval)

        #expect(model.undoLastRemoval())
        #expect(model.items.map(\.name) == ["one.txt", "two.txt", "three.txt"])
        #expect(!model.canUndoRemoval)
        #expect(!model.undoLastRemoval())

        // Multi-remove and clear are single undo batches too.
        model.select(model.items[0])
        model.select(model.items[2], extending: true)
        model.removeSelected()
        #expect(model.items.map(\.name) == ["two.txt"])
        #expect(model.undoLastRemoval())
        #expect(model.items.map(\.name) == ["one.txt", "two.txt", "three.txt"])

        model.clear()
        #expect(model.items.isEmpty)
        #expect(model.undoLastRemoval())
        #expect(model.items.count == 3)
    }

    @Test("Display sections sort and group by name, size, and type")
    @MainActor
    func displaySortingAndGrouping() throws {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let small = tempDir.appendingPathComponent("small.txt")
        try "a".write(to: small, atomically: true, encoding: .utf8)
        let big = tempDir.appendingPathComponent("big.txt")
        try String(repeating: "b", count: 4096).write(to: big, atomically: true, encoding: .utf8)
        let image = tempDir.appendingPathComponent("pic.png")
        try "not really a png".write(to: image, atomically: true, encoding: .utf8)

        let model = ShelfModel(defaults: defaults)
        model.add(urls: [small, big, image])
        #expect(model.shelfViewMode == .list)
        #expect(model.shelfSortMode == .manual)
        #expect(model.shelfGroupMode == .none)
        #expect(model.hideDuringPresentation)
        #expect(model.catOutfitPreference == .auto)
        #expect(model.catAmbientEnabled)

        model.setCatAmbientEnabled(false)
        #expect(!model.catAmbientEnabled)
        #expect(!ShelfModel(defaults: defaults).catAmbientEnabled)

        model.setShelfSortMode(.name)
        #expect(
            model.displayOrderIDs.map { URL(fileURLWithPath: $0).lastPathComponent } == [
                "big.txt", "pic.png", "small.txt",
            ])

        model.setShelfSortMode(.sizeLargest)
        #expect(model.displayOrderIDs.first?.hasSuffix("big.txt") == true)
        model.setShelfSortMode(.sizeSmallest)
        #expect(model.displayOrderIDs.first?.hasSuffix("small.txt") == true)

        model.setShelfSortMode(.manual)
        model.setShelfGroupMode(.type)
        let sections = model.displaySections
        #expect(sections.count == 2)
        #expect(sections.first?.items.first?.category == .image)
        #expect(sections.last?.items.count == 2)
        #expect(model.displayGroupHeaderCount == 2)

        model.setShelfGroupMode(.none)
        #expect(model.displayGroupHeaderCount == 0)
        #expect(model.displaySections.count == 1)
    }

    @Test("Seasonal cat outfit follows holidays over seasons")
    func seasonalCatOutfits() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func date(_ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
        }

        #expect(CatOutfit.seasonalOutfit(on: date(10, 31), calendar: calendar) == .halloween)
        #expect(CatOutfit.seasonalOutfit(on: date(10, 24), calendar: calendar) == .halloween)
        #expect(CatOutfit.seasonalOutfit(on: date(12, 25), calendar: calendar) == .christmas)
        #expect(CatOutfit.seasonalOutfit(on: date(1, 1), calendar: calendar) == .christmas)
        #expect(CatOutfit.seasonalOutfit(on: date(4, 15), calendar: calendar) == .spring)
        #expect(CatOutfit.seasonalOutfit(on: date(7, 15), calendar: calendar) == .summer)
        #expect(CatOutfit.seasonalOutfit(on: date(9, 15), calendar: calendar) == .autumn)
        #expect(CatOutfit.seasonalOutfit(on: date(11, 30), calendar: calendar) == .autumn)
        #expect(CatOutfit.seasonalOutfit(on: date(2, 10), calendar: calendar) == .winter)

        #expect(CatOutfitPreference.auto.resolvedOutfit(on: date(12, 25), calendar: calendar) == .christmas)
        #expect(CatOutfitPreference.none.resolvedOutfit(on: date(12, 25), calendar: calendar) == .none)
        #expect(CatOutfitPreference.party.resolvedOutfit(on: date(12, 25), calendar: calendar) == .party)
    }

    @Test("Ambient particles follow the outfit and season")
    func catAmbientEffects() {
        #expect(CatOutfit.winter.ambientEffect == .snow)
        #expect(CatOutfit.christmas.ambientEffect == .snow)
        #expect(CatOutfit.autumn.ambientEffect == .fallingLeaves)
        #expect(CatOutfit.halloween.ambientEffect == .spookyLeaves)
        #expect(CatOutfit.spring.ambientEffect == .petals)
        #expect(CatOutfit.summer.ambientEffect == .sparkles)
        #expect(CatOutfit.party.ambientEffect == .none)
        #expect(CatOutfit.glasses.ambientEffect == .none)
        #expect(CatOutfit.none.ambientEffect == .none)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        func date(_ month: Int, _ day: Int) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: month, day: day))!
        }

        // Auto season drives the particles (winter snow, Halloween leaves).
        #expect(
            CatOutfit.seasonalOutfit(on: date(1, 15), calendar: calendar).ambientEffect == .snow)
        #expect(
            CatOutfit.seasonalOutfit(on: date(10, 31), calendar: calendar).ambientEffect
                == .spookyLeaves)
        #expect(
            CatOutfit.seasonalOutfit(on: date(9, 15), calendar: calendar).ambientEffect
                == .fallingLeaves)
    }

    @Test("Grid mode and group headers grow the list height")
    func gridAndGroupHeights() {
        let singleList = ShelfLayout.listHeight(forItemCount: 1)
        let singleGrid = ShelfLayout.listHeight(forItemCount: 1, viewMode: .grid)
        let grouped = ShelfLayout.listHeight(forItemCount: 6, viewMode: .grid, groupCount: 2)
        let ungrouped = ShelfLayout.listHeight(forItemCount: 6, viewMode: .grid)

        // One tall cell beats one slim row; six items pack into two grid
        // rows and stay shorter than six list rows.
        #expect(singleGrid > singleList)
        #expect(ungrouped < ShelfLayout.listHeight(forItemCount: 6))
        #expect(grouped > ungrouped)
        #expect(grouped <= ShelfLayout.maximumListHeight)
    }

    @Test("New behavior settings have the expected defaults")
    @MainActor
    func behaviorDefaults() {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = ShelfModel(defaults: defaults)
        #expect(!model.showMusicWhenClosed)
        #expect(model.hideWhenFullScreen)
        #expect(model.quickPasteEnabled)
        #expect(!model.isClipboardHistoryVisible)
    }

    @Test("Drop area visibility and chat height persist and clamp")
    @MainActor
    func dropAreaAndChatHeightPersistence() {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = ShelfModel(defaults: defaults)
        #expect(model.isDropAreaVisible)
        #expect(model.intelligenceChatHeight == ShelfLayout.intelligenceChatHeight)
        #expect(!model.isNotepadVisible)
        #expect(model.isHeaderToolEnabled(.dropArea))
        #expect(model.isHeaderToolEnabled(.notepad))

        model.setDropAreaVisible(false)
        model.setIntelligenceChatHeight(10_000)
        #expect(model.intelligenceChatHeight == ShelfLayout.maximumIntelligenceChatHeight)

        let reloaded = ShelfModel(defaults: defaults)
        #expect(!reloaded.isDropAreaVisible)
        #expect(reloaded.intelligenceChatHeight == ShelfLayout.maximumIntelligenceChatHeight)

        reloaded.setIntelligenceChatHeight(10)
        #expect(reloaded.intelligenceChatHeight == ShelfLayout.minimumIntelligenceChatHeight)
    }

    @Test("Existing header tool choices gain the drop area and notepad tools once")
    @MainActor
    func headerToolsMigration() {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // A pre-existing customization with the new tools turned off.
        defaults.set([HeaderTool.paste.rawValue], forKey: "raf.enabledHeaderTools.v1")

        let model = ShelfModel(defaults: defaults)
        #expect(model.isHeaderToolEnabled(.paste))
        #expect(model.isHeaderToolEnabled(.dropArea))
        #expect(model.isHeaderToolEnabled(.notepad))
        #expect(!model.isHeaderToolEnabled(.timer))

        // Disabling them afterwards sticks across relaunches.
        model.setHeaderToolEnabled(.notepad, enabled: false)
        let reloaded = ShelfModel(defaults: defaults)
        #expect(!reloaded.isHeaderToolEnabled(.notepad))
        #expect(reloaded.isHeaderToolEnabled(.dropArea))
    }

    @Test("Notepads create, save text, rename, select, and delete persistently")
    @MainActor
    func notepadStore() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-notepad-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("notebooks.json")

        let store = NotepadStore(fileURL: fileURL)
        #expect(store.notebooks.isEmpty)
        #expect(store.selectedNotebook == nil)

        let first = store.createNotebook(named: "Ideas")
        #expect(store.selectedNotebook?.id == first.id)

        let second = store.createNotebook(named: "Journal")
        #expect(store.selectedNotebook?.id == second.id)
        #expect(store.notebooks.count == 2)

        store.updateText(id: second.id, text: "dear diary")
        store.renameNotebook(id: second.id, name: "Diary")
        store.selectNotebook(id: first.id)

        let reloaded = NotepadStore(fileURL: fileURL)
        #expect(reloaded.notebooks.count == 2)
        #expect(reloaded.selectedNotebook?.id == first.id)
        #expect(reloaded.notebooks.first(where: { $0.id == second.id })?.name == "Diary")
        #expect(reloaded.notebooks.first(where: { $0.id == second.id })?.text == "dear diary")

        // Writing after switching notebooks lands in the selected
        // notebook only — the editor must never keep writing into
        // the previously open one.
        reloaded.updateText(id: reloaded.selectedNotebook!.id, text: "idea two")
        #expect(reloaded.notebooks.first(where: { $0.id == first.id })?.text == "idea two")
        #expect(reloaded.notebooks.first(where: { $0.id == second.id })?.text == "dear diary")

        // Deleting the selected notebook falls back to a remaining one.
        reloaded.deleteNotebook(id: first.id)
        #expect(reloaded.notebooks.count == 1)
        #expect(reloaded.selectedNotebook?.id == second.id)

        reloaded.deleteNotebook(id: second.id)
        #expect(reloaded.notebooks.isEmpty)
        #expect(reloaded.selectedNotebook == nil)
    }

    @Test("Tool detail height tracks short bodies and caps long ones")
    @MainActor
    func toolCallDetailHeight() {
        // Short arguments JSON: two wrapped lines, no tall empty gap.
        let short = IntelligenceChatView.toolCallDetailHeight(for: "{\"path\": \".\"}")
        #expect(short < 40)

        // A long multi-line result caps at 140pt and scrolls.
        let longBody = (0..<60).map { "line \($0) with some detail text here" }
            .joined(separator: "\n")
        #expect(IntelligenceChatView.toolCallDetailHeight(for: longBody) == 140)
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
        #expect(model.systemStatsRefreshInterval == .twoSeconds)
        #expect(!model.closedActivitiesCanOpenPeek)
        #expect(model.closedWidgetOrder == ClosedIslandWidget.defaultOrder)
        #expect(
            model.closedWidgetsEnabled
                == Set(ClosedIslandWidget.allCases.filter(\.isEnabledByDefault)))
        #expect(!model.isClosedWidgetEnabled(.cpu))
        #expect(!model.isClosedWidgetEnabled(.memory))
        #expect(!model.isClosedWidgetEnabled(.network))
        #expect(model.closedWing(for: .items) == .left)
        #expect(model.closedWing(for: .timer) == .right)
        #expect(model.closedWing(for: .music) == .right)
        #expect(model.closedWing(for: .calendar) == .right)
        #expect(model.closedWing(for: .battery) == .right)
        #expect(model.closedWing(for: .intelligence) == .left)
        #expect(model.closedWing(for: .cpu) == .right)
        #expect(model.closedWing(for: .memory) == .right)
        #expect(model.closedWing(for: .network) == .right)
        #expect(model.isClosedWidgetEnabled(.intelligence))
        #expect(model.intelligenceWingActivity == .none)
        #expect(!model.intelligenceCompletionSoundEnabled)
        // Sized to the centered slot of the cat form actually drawn
        // (form width + 8pt centering padding per side): yarn-only
        // while working, hearts when celebrating, asleep when failed.
        #expect(ClosedIslandWidget.intelligence.contentWidth(itemCount: 0, intelligenceActivity: .working) == 45)
        #expect(
            ClosedIslandWidget.intelligence.contentWidth(itemCount: 0, intelligenceActivity: .finished(succeeded: true))
                == 60)
        #expect(
            ClosedIslandWidget.intelligence.contentWidth(
                itemCount: 0, intelligenceActivity: .finished(succeeded: false)) == 46)
    }

    @Test("System-stat widgets stay off by default and appear on their wing when enabled")
    @MainActor
    func systemStatWidgetsVisibility() {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = ShelfModel(defaults: defaults)

        func rightWidgets() -> [ClosedIslandWidget] {
            model.closedWidgets(
                on: .right,
                hasItems: false,
                hasTimer: false,
                hasMusic: false,
                hasCalendar: false,
                batteryPercent: nil,
                isCharging: false,
                includeActivities: false
            )
        }

        // Off by default: nothing system-related on the right wing,
        // even though the other default widgets are enabled (they are
        // simply not present without items/timer/music/activity).
        #expect(rightWidgets().isEmpty)

        // Enabled system widgets are passive readouts: they show even
        // with `includeActivities` off, unlike calendar/battery.
        model.setClosedWidgetEnabled(.cpu, enabled: true)
        model.setClosedWidgetEnabled(.memory, enabled: true)
        model.setClosedWidgetEnabled(.network, enabled: true)
        #expect(rightWidgets() == [.cpu, .memory, .network])

        // Turning one back off removes only that readout.
        model.setClosedWidgetEnabled(.memory, enabled: false)
        #expect(rightWidgets() == [.cpu, .network])
    }

    @Test("System stats math: CPU ticks, memory usage, byte rates, and rate formatting")
    func systemStatsMath() {
        // 50% busy: user+system gained 100 ticks, idle gained 100.
        #expect(
            SystemStatsSampler.cpuPercent(
                previous: [100, 100, 100, 0],
                current: [150, 150, 200, 0]) == 50)
        // Fully idle / fully busy edges.
        #expect(
            SystemStatsSampler.cpuPercent(
                previous: [0, 0, 0, 0],
                current: [0, 0, 100, 0]) == 0)
        #expect(
            SystemStatsSampler.cpuPercent(
                previous: [0, 0, 0, 0],
                current: [50, 50, 0, 0]) == 100)
        // No elapsed ticks and too-short snapshots have no reading.
        #expect(
            SystemStatsSampler.cpuPercent(
                previous: [10, 10, 10, 10],
                current: [10, 10, 10, 10]) == nil)
        #expect(
            SystemStatsSampler.cpuPercent(previous: [1, 2], current: [3, 4]) == nil)

        #expect(SystemStatsSampler.memoryUsage(totalBytes: 1000, usedBytes: 750) == 75)
        #expect(SystemStatsSampler.memoryUsage(totalBytes: 1000, usedBytes: 0) == 0)
        #expect(SystemStatsSampler.memoryUsage(totalBytes: 1000, usedBytes: 1000) == 100)
        #expect(SystemStatsSampler.memoryUsage(totalBytes: 0, usedBytes: 0) == 0)
        // Used larger than total (cache accounting quirks) clamps to 100.
        #expect(SystemStatsSampler.memoryUsage(totalBytes: 100, usedBytes: 250) == 100)

        let rates = SystemStatsSampler.byteRates(
            previousDownloaded: 1000,
            previousUploaded: 500,
            currentDownloaded: 3000,
            currentUploaded: 1500,
            elapsedSeconds: 2)
        #expect(rates?.downloadBytesPerSecond == 1000)
        #expect(rates?.uploadBytesPerSecond == 500)
        // A counter that went backwards (reset) reads 0, not garbage.
        let reset = SystemStatsSampler.byteRates(
            previousDownloaded: 5000,
            previousUploaded: 500,
            currentDownloaded: 100,
            currentUploaded: 1000,
            elapsedSeconds: 1)
        #expect(reset?.downloadBytesPerSecond == 0)
        #expect(reset?.uploadBytesPerSecond == 500)
        #expect(
            SystemStatsSampler.byteRates(
                previousDownloaded: 0,
                previousUploaded: 0,
                currentDownloaded: 10,
                currentUploaded: 10,
                elapsedSeconds: 0) == nil)

        #expect(SystemStatsSampler.formatRate(0) == "0B")
        #expect(SystemStatsSampler.formatRate(512) == "512B")
        #expect(SystemStatsSampler.formatRate(1023) == "1023B")
        #expect(SystemStatsSampler.formatRate(1024) == "1.0K")
        #expect(SystemStatsSampler.formatRate(1536) == "1.5K")
        #expect(SystemStatsSampler.formatRate(2_500_000) == "2.4M")
        #expect(SystemStatsSampler.formatRate(1_073_741_824) == "1.0G")
        #expect(SystemStatsSampler.formatRate(-5) == "0B")
    }

    @Test("Sampler first sample is a baseline; rates appear from the second sample")
    func samplerBaselineBehavior() {
        let sampler = SystemStatsSampler()

        // CPU/network are differences, so the first sample can only
        // establish the baseline; memory is absolute and works at once.
        let first = sampler.sample()
        #expect(first.cpuPercent == nil)
        #expect(first.downloadBytesPerSecond == nil)
        #expect(first.uploadBytesPerSecond == nil)
        #expect(first.memoryTotalBytes > 0)
        #expect(first.memoryUsedBytes <= first.memoryTotalBytes)
        #expect((0...100).contains(first.memoryUsedPercent))

        // With a baseline in place (elapsed faked to 1s), rates exist.
        let second = sampler.sample(now: Date().addingTimeInterval(1))
        #expect(second.downloadBytesPerSecond != nil)
        #expect(second.uploadBytesPerSecond != nil)
    }

    @Test("System stats refresh interval persists and defaults to two seconds")
    @MainActor
    func systemStatsRefreshIntervalPersistence() {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = ShelfModel(defaults: defaults)
        #expect(model.systemStatsRefreshInterval == .twoSeconds)

        model.setSystemStatsRefreshInterval(.thirtySeconds)
        #expect(model.systemStatsRefreshInterval == .thirtySeconds)
        #expect(ShelfModel(defaults: defaults).systemStatsRefreshInterval == .thirtySeconds)

        // Re-setting the same value is a no-op; every offered option
        // round-trips through persistence.
        model.setSystemStatsRefreshInterval(.thirtySeconds)
        for interval in SystemStatsRefreshInterval.allCases {
            model.setSystemStatsRefreshInterval(interval)
            #expect(
                ShelfModel(defaults: defaults).systemStatsRefreshInterval == interval)
        }
        #expect(SystemStatsRefreshInterval.allCases.map(\.seconds) == [1, 2, 5, 10, 30, 60])
    }

    @Test("Closed island controller samples only while system stats are enabled")
    @MainActor
    func systemStatsSamplingToggle() {
        let controller = ClosedIslandController()
        #expect(controller.systemStats == nil)

        // Enabling samples immediately (memory is absolute; CPU and
        // network wait for the baseline), disabling clears it all.
        controller.setSystemStatsEnabled(true, refreshInterval: 5)
        #expect(controller.systemStats?.memoryTotalBytes ?? 0 > 0)
        #expect(controller.systemStats?.cpuPercent == nil)

        controller.setSystemStatsEnabled(false, refreshInterval: 5)
        #expect(controller.systemStats == nil)

        // Re-enabling at a different interval restarts cleanly.
        controller.setSystemStatsEnabled(true, refreshInterval: 1)
        #expect(controller.systemStats != nil)
        controller.setSystemStatsEnabled(false, refreshInterval: 1)
        #expect(controller.systemStats == nil)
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

    @Test("Intelligence wing activity tracks requests, flashes, clears, and persists its sound toggle")
    @MainActor
    func intelligenceWingActivity() async throws {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Pre-widget install: only items was enabled. The one-time
        // migration gains the intelligence widget without enabling
        // the others it had off.
        defaults.set(["items"], forKey: "raf.closedWidgets.enabled.v1")
        let model = ShelfModel(defaults: defaults)
        #expect(model.isClosedWidgetEnabled(.items))
        #expect(model.isClosedWidgetEnabled(.intelligence))
        #expect(!model.isClosedWidgetEnabled(.timer))

        func leftWidgets() -> [ClosedIslandWidget] {
            model.closedWidgets(
                on: .left,
                hasItems: false,
                hasTimer: false,
                hasMusic: false,
                hasCalendar: false,
                batteryPercent: nil,
                isCharging: false,
                includeActivities: false
            )
        }

        #expect(leftWidgets().isEmpty)

        // Working opens the peek on its own (includeActivities off),
        // on the intelligence widget's wing.
        model.beginIntelligenceRequest()
        #expect(model.intelligenceWingActivity == .working)
        #expect(leftWidgets() == [.intelligence])

        // Finished flashes, success and failure alike...
        model.finishIntelligenceRequest(succeeded: true)
        #expect(model.intelligenceWingActivity == .finished(succeeded: true))
        #expect(leftWidgets() == [.intelligence])

        model.finishIntelligenceRequest(succeeded: false)
        #expect(model.intelligenceWingActivity == .finished(succeeded: false))

        // ...then clears so the indicator leaves the wing. Poll in
        // short turns so the main-queue expiry gets to run.
        for _ in 0..<30 where model.intelligenceWingActivity != .none {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(model.intelligenceWingActivity == .none)
        #expect(leftWidgets().isEmpty)

        // A new request cancels a pending flash.
        model.finishIntelligenceRequest(succeeded: true)
        model.beginIntelligenceRequest()
        #expect(model.intelligenceWingActivity == .working)

        // Disabling the widget hides the indicator even mid-request.
        model.setClosedWidgetEnabled(.intelligence, enabled: false)
        #expect(leftWidgets().isEmpty)
        let reloadedDisabled = ShelfModel(defaults: defaults)
        #expect(!reloadedDisabled.isClosedWidgetEnabled(.intelligence))

        // The completion-sound setting persists (and stays off by
        // default, asserted in the defaults test above).
        model.setIntelligenceCompletionSoundEnabled(true)
        let reloaded = ShelfModel(defaults: defaults)
        #expect(reloaded.intelligenceCompletionSoundEnabled)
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

    @Test("Chat history persists, groups, forks at a message, and deletes")
    func chatHistoryStore() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-chat-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("chat-history.json")

        let now = Date()
        let first = IntelligenceChatMessage(isUser: true, text: "one")
        let second = IntelligenceChatMessage(isUser: false, text: "two")
        let third = IntelligenceChatMessage(isUser: true, text: "three")
        let source = ChatConversation(
            title: "Trip",
            group: "Work",
            createdAt: now,
            updatedAt: now,
            messages: [first, second, third],
            parentID: nil
        )

        let store = ChatHistoryStore(fileURL: fileURL)
        store.upsert(source)
        store.rename(id: source.id, title: "Trip v2")
        store.setGroup(id: source.id, group: " Planning ")
        #expect(store.conversation(withID: source.id)?.title == "Trip v2")
        #expect(store.conversation(withID: source.id)?.group == "Planning")
        #expect(store.groupNames == ["Planning"])

        let branch = store.fork(conversationID: source.id, atMessageID: second.id)
        #expect(branch?.parentID == source.id)
        #expect(branch?.group == "Planning")
        #expect(branch?.title == "Trip v2 (fork)")
        #expect(branch?.messages.map(\.id) == [first.id, second.id])
        #expect(store.conversation(withID: source.id)?.messages.count == 3)

        let wholeBranch = store.fork(conversationID: source.id)
        #expect(wholeBranch?.messages.count == 3)
        #expect(store.conversations.count == 3)

        if let wholeBranch {
            store.delete(id: wholeBranch.id)
        }
        #expect(store.conversations.count == 2)

        let reloaded = ChatHistoryStore(fileURL: fileURL)
        #expect(reloaded.conversations.count == 2)
        #expect(reloaded.conversation(withID: source.id)?.title == "Trip v2")
        #expect(reloaded.conversation(withID: source.id)?.group == "Planning")
        #expect(reloaded.groupNames == ["Planning"])
    }

    @Test("Chat controller forks the active chat and groups conversations for history")
    @MainActor
    func chatControllerLifecycle() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-chat-controller-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("chat-history.json")

        let now = Date()
        let first = IntelligenceChatMessage(isUser: true, text: "hello")
        let second = IntelligenceChatMessage(isUser: false, text: "hi")
        let third = IntelligenceChatMessage(isUser: true, text: "again")
        let source = ChatConversation(
            title: "Source",
            group: "",
            createdAt: now,
            updatedAt: now,
            messages: [first, second, third],
            parentID: nil
        )

        let store = ChatHistoryStore(fileURL: fileURL)
        store.upsert(source)

        let controller = IntelligenceChatController(store: store)
        #expect(controller.activeConversationID == source.id)
        #expect(controller.messages.map(\.id) == [first.id, second.id, third.id])

        controller.forkActiveConversation(atMessageID: second.id)
        #expect(controller.activeConversation?.messages.map(\.id) == [first.id, second.id])
        #expect(controller.activeConversation?.parentID == source.id)
        #expect(controller.conversations.count == 2)

        if let branchID = controller.activeConversationID {
            controller.renameConversation(id: branchID, title: "Branch")
            controller.setConversationGroup(id: branchID, group: "Ideas")
            #expect(controller.activeConversation?.title == "Branch")
            #expect(controller.activeConversation?.group == "Ideas")
            #expect(controller.groupNames == ["Ideas"])
            #expect(controller.groupedConversations.first?.group == "Ideas")
            #expect(controller.groupedConversations.last?.group == "")
            controller.deleteConversation(id: branchID)
        }
        #expect(controller.activeConversationID == nil)
        #expect(controller.conversations.map(\.id) == [source.id])
    }

    @Test("Sending while a document is still extracting queues behind extraction")
    @MainActor
    func chatSendQueuesBehindExtraction() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-chat-queue-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("chat-history.json")

        let store = ChatHistoryStore(fileURL: fileURL)
        let controller = IntelligenceChatController(store: store)

        // Extraction that has not finished yet when the user hits Send.
        var attachment = ChatAttachment(
            url: tempDir.appendingPathComponent("delayed.pdf")
        )
        attachment.isExtracting = true
        attachment.extractionTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            return "delayed document text"
        }

        // Empty base URL makes the local backend fail fast after the
        // queued extraction, so the test stays off the network.
        let configuration = LLMConfiguration(
            backend: .ollama,
            baseURL: "",
            modelName: "test-model"
        )
        await controller.send(
            "summarize this",
            attachments: [attachment],
            configuration: configuration
        )

        #expect(controller.messages.count == 2)
        #expect(controller.messages.first?.text == "summarize this")
        #expect(controller.messages.first?.attachmentNames == ["delayed.pdf"])
        #expect(
            controller.messages.first?.contextText.contains("delayed document text") == true
        )
        #expect(controller.messages.last?.text == "__chat_error__")

        let reloaded = ChatHistoryStore(fileURL: fileURL)
        #expect(
            reloaded.conversations.first?.messages.first?.contextText
                .contains("delayed document text") == true
        )
    }

    @Test("Markdown segments split fenced code blocks from text")
    func markdownSegments() {
        #expect(IntelligenceChatView.markdownSegments("plain text") == [.text("plain text")])

        let fenced = "before\n\n```swift\nlet answer = 42\nprint(answer)\n```\n\nafter"
        #expect(
            IntelligenceChatView.markdownSegments(fenced) == [
                .text("before"),
                .code(language: "swift", code: "let answer = 42\nprint(answer)"),
                .text("after"),
            ])

        // An unclosed fence runs to the end; a bare fence has no language.
        #expect(
            IntelligenceChatView.markdownSegments("```\ncode only")
                == [.code(language: "", code: "code only")])
    }

    @Test("Regenerating replaces the last reply by re-asking the last user message")
    @MainActor
    func chatRegenerateReplacesLastReply() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-chat-regen-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let fileURL = tempDir.appendingPathComponent("chat-history.json")

        let now = Date()
        let user = IntelligenceChatMessage(isUser: true, text: "question", date: now)
        let assistant = IntelligenceChatMessage(isUser: false, text: "old answer", date: now)
        let source = ChatConversation(
            title: "Regen",
            group: "",
            createdAt: now,
            updatedAt: now,
            messages: [user, assistant],
            parentID: nil
        )

        let store = ChatHistoryStore(fileURL: fileURL)
        store.upsert(source)
        let controller = IntelligenceChatController(store: store)

        // Empty base URL makes the local backend fail fast (no network):
        // the old reply must still be replaced by the failure sentinel,
        // with the user message untouched and still first.
        let configuration = LLMConfiguration(
            backend: .ollama,
            baseURL: "",
            modelName: "test-model"
        )
        await controller.regenerateLastReply(configuration: configuration)

        #expect(controller.messages.count == 2)
        #expect(controller.messages.first?.id == user.id)
        #expect(controller.messages.first?.text == "question")
        #expect(controller.messages.last?.text == "__chat_error__")
        #expect(controller.isResponding == false)

        // Ending on a user message: nothing to regenerate, no-op.
        let dangling = ChatConversation(
            title: "Dangling",
            group: "",
            createdAt: now,
            updatedAt: now.addingTimeInterval(60),
            messages: [IntelligenceChatMessage(isUser: true, text: "unanswered")],
            parentID: nil
        )
        store.upsert(dangling)
        let danglingController = IntelligenceChatController(store: store)
        #expect(danglingController.activeConversationID == dangling.id)
        await danglingController.regenerateLastReply(configuration: configuration)
        #expect(danglingController.messages.count == 1)
        #expect(danglingController.messages.first?.text == "unanswered")
    }

    @Test("Regenerating in a multi-exchange chat keeps earlier exchanges and the last user message")
    @MainActor
    func chatRegenerateMultiExchange() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-chat-regen-multi-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let fileURL = tempDir.appendingPathComponent("chat-history.json")

        let now = Date()
        let user1 = IntelligenceChatMessage(isUser: true, text: "first question", date: now)
        let assistant1 = IntelligenceChatMessage(
            isUser: false, text: "first answer", date: now.addingTimeInterval(1))
        let user2 = IntelligenceChatMessage(
            isUser: true, text: "second question", date: now.addingTimeInterval(2))
        let assistant2 = IntelligenceChatMessage(
            isUser: false, text: "second answer (stale)", date: now.addingTimeInterval(3))
        let source = ChatConversation(
            title: "Regen multi",
            group: "",
            createdAt: now,
            updatedAt: now.addingTimeInterval(3),
            messages: [user1, assistant1, user2, assistant2],
            parentID: nil
        )

        let store = ChatHistoryStore(fileURL: fileURL)
        store.upsert(source)
        let controller = IntelligenceChatController(store: store)

        // Fail-fast backend: regenerate must replace ONLY the last
        // reply. Earlier it truncated from the previous assistant
        // message, deleting the whole second exchange and leaving the
        // new answer attached to the first question.
        let configuration = LLMConfiguration(
            backend: .ollama,
            baseURL: "",
            modelName: "test-model"
        )
        await controller.regenerateLastReply(configuration: configuration)

        #expect(controller.messages.count == 4)
        #expect(controller.messages[0].id == user1.id)
        #expect(controller.messages[1].id == assistant1.id)
        #expect(controller.messages[1].text == "first answer")
        #expect(controller.messages[2].id == user2.id)
        #expect(controller.messages[2].text == "second question")
        #expect(controller.messages[3].text == "__chat_error__")
        #expect(controller.isResponding == false)

        // And the persisted copy agrees (no corruption on disk).
        let reloaded = ChatHistoryStore(fileURL: fileURL)
        let saved = reloaded.conversations.first(where: { $0.id == source.id })
        #expect(saved?.messages.count == 4)
        #expect(saved?.messages[2].text == "second question")
    }

    @Test("Editing or retrying a user message discards later turns and re-asks from it")
    @MainActor
    func chatEditAndRetryUserMessage() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-chat-edit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let fileURL = tempDir.appendingPathComponent("chat-history.json")

        let now = Date()
        let user1 = IntelligenceChatMessage(isUser: true, text: "first question", date: now)
        let assistant1 = IntelligenceChatMessage(
            isUser: false, text: "first answer", date: now.addingTimeInterval(1))
        let user2 = IntelligenceChatMessage(
            isUser: true, text: "second question", date: now.addingTimeInterval(2))
        let assistant2 = IntelligenceChatMessage(
            isUser: false, text: "second answer", date: now.addingTimeInterval(3))
        let source = ChatConversation(
            title: "first question",
            group: "",
            createdAt: now,
            updatedAt: now.addingTimeInterval(3),
            messages: [user1, assistant1, user2, assistant2],
            parentID: nil
        )

        let store = ChatHistoryStore(fileURL: fileURL)
        // Fail-fast backend (no network): each re-ask ends in the
        // error sentinel, which is exactly what lets us assert the
        // truncation/editing without a live model.
        let configuration = LLMConfiguration(
            backend: .ollama,
            baseURL: "",
            modelName: "test-model"
        )

        // Retry the FIRST user message: the whole rest is discarded
        // and only its fresh (failed) reply remains.
        store.upsert(source)
        let retryController = IntelligenceChatController(store: store)
        await retryController.retryUserMessage(id: user1.id, configuration: configuration)
        #expect(retryController.messages.count == 2)
        #expect(retryController.messages[0].id == user1.id)
        #expect(retryController.messages[0].text == "first question")
        #expect(retryController.messages[1].text == "__chat_error__")

        // Edit the SECOND user message: earlier exchange intact, the
        // message keeps its identity with the new text, and a fresh
        // reply follows it.
        store.upsert(source)
        let editController = IntelligenceChatController(store: store)
        await editController.editUserMessage(
            id: user2.id, newText: "  edited second question  ", configuration: configuration)
        #expect(editController.messages.count == 4)
        #expect(editController.messages[0].id == user1.id)
        #expect(editController.messages[1].id == assistant1.id)
        #expect(editController.messages[1].text == "first answer")
        #expect(editController.messages[2].id == user2.id)
        #expect(editController.messages[2].text == "edited second question")
        #expect(editController.messages[3].text == "__chat_error__")

        // Whitespace-only edits and unknown ids are no-ops.
        store.upsert(source)
        let noopController = IntelligenceChatController(store: store)
        await noopController.editUserMessage(
            id: user2.id, newText: "   ", configuration: configuration)
        await noopController.retryUserMessage(id: UUID(), configuration: configuration)
        #expect(noopController.messages.count == 4)
        #expect(noopController.messages[2].text == "second question")
        #expect(noopController.messages[3].text == "second answer")
        #expect(noopController.isResponding == false)
    }

    @Test("Folder tools list, read, search, and info inside attached roots only")
    @MainActor
    func folderToolsResearch() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-chat-tools-\(UUID().uuidString)", isDirectory: true)
        let docsDir = tempDir.appendingPathComponent("docs", isDirectory: true)
        try FileManager.default.createDirectory(at: docsDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let readme = tempDir.appendingPathComponent("README.md")
        try "hello research\nsecond line with needle\n".write(
            to: readme, atomically: true, encoding: .utf8)
        try "another NEEDLE here\n".write(
            to: docsDir.appendingPathComponent("guide.txt"), atomically: true, encoding: .utf8)

        let roots = [tempDir.path]
        func run(_ name: String, _ args: String) async -> (result: String, isError: Bool) {
            await ChatFolderTools.execute(name: name, argumentsJSON: args, allowedRoots: roots)
        }

        let list = await run("list_directory", #"{"path": "."}"#)
        #expect(!list.isError)
        #expect(list.result.contains("README.md"))
        #expect(list.result.contains("docs/ (folder)"))

        let read = await run("read_file", #"{"path": "README.md"}"#)
        #expect(!read.isError)
        #expect(read.result.contains("second line with needle"))

        let byName = await run("search_files", #"{"path": ".", "query": "GUIDE"}"#)
        #expect(!byName.isError)
        #expect(byName.result.contains("docs/guide.txt"))

        let byContent = await run("search_content", #"{"path": ".", "pattern": "needle"}"#)
        #expect(!byContent.isError)
        #expect(byContent.result.contains("README.md:2"))
        #expect(byContent.result.contains("docs/guide.txt:1"))

        let info = await run("file_info", #"{"path": "README.md"}"#)
        #expect(!info.isError)
        #expect(info.result.contains("Type: file"))

        // Outside the attached folder: refused before touching disk.
        let escape = await run("read_file", #"{"path": "../secret.txt"}"#)
        #expect(escape.isError)
        #expect(escape.result.contains("outside"))

        let absolute = await run("read_file", #"{"path": "/etc/hosts"}"#)
        #expect(absolute.isError)

        let unknown = await run("delete_everything", "{}")
        #expect(unknown.isError)

        let record = ChatToolCallRecord(
            name: "search_files",
            argumentsDetail: "{\"path\": \"/tmp/x\", \"query\": \"guide\"}"
        )
        #expect(record.summary == "path = /tmp/x")
        #expect(record.isRunning)
    }

    @Test("Folder resolution accepts plain home-folder names and rejects escapes")
    func folderResolveHomeFolders() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-resolve-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let home = NSHomeDirectory()
        let desktop = ChatFolderTools.canonical(
            (home as NSString).appendingPathComponent("Desktop"))

        // The reported failure: the model passed just "Desktop".
        #expect(try ChatFolderTools.resolve(pathArg: "Desktop", roots: [tempDir.path]) == desktop)
        #expect(try ChatFolderTools.resolve(pathArg: "desktop", roots: [tempDir.path]) == desktop)
        #expect(try ChatFolderTools.resolve(pathArg: "Desktop", roots: []) == desktop)
        #expect(try ChatFolderTools.resolve(pathArg: "~/Desktop", roots: []) == desktop)

        // No attachment: "." / "~" / omitted path mean the home folder.
        let homeCanonical = ChatFolderTools.canonical(NSHomeDirectory())
        #expect(try ChatFolderTools.resolve(pathArg: "~", roots: []) == homeCanonical)
        #expect(try ChatFolderTools.resolve(pathArg: ".", roots: []) == homeCanonical)
        #expect(try ChatFolderTools.resolve(pathArg: "", roots: []) == homeCanonical)
        #expect(
            try ChatFolderTools.resolve(pathArg: "Documents/Downloads", roots: [tempDir.path])
                == ChatFolderTools.canonical(
                    (home as NSString).appendingPathComponent("Documents/Downloads")))

        // Relative paths inside an attached folder still resolve there.
        let inside = try ChatFolderTools.resolve(pathArg: "note.txt", roots: [tempDir.path])
        #expect(inside.hasSuffix("/note.txt"))
        #expect(inside.hasPrefix(ChatFolderTools.canonical(tempDir.path) + "/"))

        // Escapes and unrelated absolute paths stay refused.
        for rejectedPath in ["../secret", "/etc/hosts"] {
            var rejected = false
            do {
                _ = try ChatFolderTools.resolve(pathArg: rejectedPath, roots: [tempDir.path])
            } catch {
                rejected = true
            }
            #expect(rejected)
        }

        // A bare relative name with nothing attached and no home
        // folder match cannot be resolved.
        var rejected = false
        do {
            _ = try ChatFolderTools.resolve(pathArg: "somewhere", roots: [])
        } catch {
            rejected = true
        }
        #expect(rejected)
    }

    @Test("Attached files resolve by exact path and bare filename, siblings stay refused")
    func attachedFilesResolve() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-resolve-files-\(UUID().uuidString)", isDirectory: true)
        let outsideDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-outside-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outsideDir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: tempDir)
            try? FileManager.default.removeItem(at: outsideDir)
        }

        // The reported failure: a dropped image lives outside every
        // tool root, and the model passes back just its bare name.
        let imageURL = outsideDir.appendingPathComponent("RafChatDrop-TEST.png")
        try Data([0x89, 0x50]).write(to: imageURL)
        let siblingURL = outsideDir.appendingPathComponent("other.png")
        try Data([0x89]).write(to: siblingURL)

        let roots = [tempDir.path]
        let allowed = [imageURL.path]
        let canonicalImage = ChatFolderTools.canonical(imageURL.path)
        #expect(
            try ChatFolderTools.resolve(
                pathArg: "RafChatDrop-TEST.png", roots: roots, allowedFilePaths: allowed)
                == canonicalImage)
        #expect(
            try ChatFolderTools.resolve(
                pathArg: imageURL.path, roots: roots, allowedFilePaths: allowed)
                == canonicalImage)

        // A sibling of an attached file is not attached itself:
        // refused by absolute path, and by bare name with no roots.
        for refused in [siblingURL.path] {
            var rejected = false
            do {
                _ = try ChatFolderTools.resolve(
                    pathArg: refused, roots: roots, allowedFilePaths: allowed)
            } catch {
                rejected = true
            }
            #expect(rejected)
        }
        var bareRejected = false
        do {
            _ = try ChatFolderTools.resolve(
                pathArg: "other.png", roots: [], allowedFilePaths: allowed)
        } catch {
            bareRejected = true
        }
        #expect(bareRejected)
    }

    /// A small synthetic PNG (pure red, exactly 120×80 pixels) for
    /// image-tool tests. Drawn through a raw CGContext so the
    /// backing scale cannot double the pixel dimensions.
    private func syntheticPNG(at url: URL) throws {
        let context = try #require(
            CGContext(
                data: nil, width: 120, height: 80, bitsPerComponent: 8,
                bytesPerRow: 480, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        try (data as Data).write(to: url)
    }

    @Test("analyze_image and read_file describe images, including by bare attached filename")
    @MainActor
    func imageTools() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-image-tools-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let imageURL = tempDir.appendingPathComponent("RafChatDrop-TEST.png")
        try syntheticPNG(at: imageURL)
        try "plain text\n".write(
            to: tempDir.appendingPathComponent("note.txt"), atomically: true, encoding: .utf8)

        // No folder root at all: the attached file alone is enough,
        // addressed by the bare filename the model naturally sends.
        func run(_ name: String, _ args: String) async -> (result: String, isError: Bool) {
            await ChatFolderTools.execute(
                name: name, argumentsJSON: args, allowedRoots: [],
                allowedFilePaths: [imageURL.path])
        }

        let analyzed = await run("analyze_image", #"{"path": "RafChatDrop-TEST.png"}"#)
        #expect(!analyzed.isError)
        #expect(analyzed.result.contains("120×80"))
        #expect(analyzed.result.contains("Dominant colors:"))
        #expect(analyzed.result.contains("OCR text"))

        // read_file on an image returns the analysis, not an error,
        // even though the picture contains no words.
        let read = await run("read_file", #"{"path": "RafChatDrop-TEST.png"}"#)
        #expect(!read.isError)
        #expect(read.result.contains("Image analysis"))

        let info = await run("file_info", #"{"path": "RafChatDrop-TEST.png"}"#)
        #expect(!info.isError)
        #expect(info.result.contains("Pixels: 120×80"))

        // analyze_image refuses non-images.
        let wrongType = await ChatFolderTools.execute(
            name: "analyze_image", argumentsJSON: #"{"path": "note.txt"}"#,
            allowedRoots: [tempDir.path])
        #expect(wrongType.isError)
    }

    @Test("grep_search matches regexes with glob filtering; listings sort by modification")
    @MainActor
    func grepAndSortedListing() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-grep-\(UUID().uuidString)", isDirectory: true)
        let oldFolder = tempDir.appendingPathComponent("oldFolder", isDirectory: true)
        let newFolder = tempDir.appendingPathComponent("newFolder", isDirectory: true)
        try FileManager.default.createDirectory(at: oldFolder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: newFolder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        try "func alpha() {}\nlet Beta = 1\n".write(
            to: tempDir.appendingPathComponent("code.swift"), atomically: true, encoding: .utf8)
        try "func notcode here\n".write(
            to: tempDir.appendingPathComponent("notes.md"), atomically: true, encoding: .utf8)

        // Set folder mtimes last (creating contents bumps them).
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1_000_000)], ofItemAtPath: oldFolder.path)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 2_000_000)], ofItemAtPath: newFolder.path)

        let roots = [tempDir.path]
        func run(_ name: String, _ args: String) async -> (result: String, isError: Bool) {
            await ChatFolderTools.execute(name: name, argumentsJSON: args, allowedRoots: roots)
        }

        // grep: regex match, glob keeps notes.md out.
        let grep = await run(
            "grep_search", #"{"path": ".", "pattern": "func\\s+\\w+", "glob": "*.swift"}"#)
        #expect(!grep.isError)
        #expect(grep.result.contains("code.swift:1"))
        #expect(!grep.result.contains("notes.md"))

        // Case-insensitive by default; case_sensitive narrows it.
        let insensitive = await run("grep_search", #"{"path": ".", "pattern": "beta"}"#)
        #expect(insensitive.result.contains("code.swift:2"))
        let sensitive = await run(
            "grep_search", #"{"path": ".", "pattern": "beta", "case_sensitive": "true"}"#)
        #expect(!sensitive.isError)
        #expect(sensitive.result.contains("No matches"))

        // Invalid regex becomes a helpful error, not a crash.
        let invalid = await run("grep_search", #"{"path": ".", "pattern": "("}"#)
        #expect(invalid.isError)

        // Sorted listing: newest folder first, folder lines carry dates.
        let sorted = await run(
            "list_directory", #"{"path": ".", "sort_by": "modified"}"#)
        #expect(!sorted.isError)
        #expect(sorted.result.contains("sorted by modification date (newest first)"))
        #expect(sorted.result.contains("newFolder/ (folder) — "))
        let newPos = sorted.result.range(of: "newFolder")?.lowerBound
        let oldPos = sorted.result.range(of: "oldFolder")?.lowerBound
        #expect(newPos != nil && oldPos != nil && newPos! < oldPos!)

        // grep works without any attachment via a home folder name:
        // searching Desktop for something absent still resolves.
        let noAttach = await ChatFolderTools.execute(
            name: "grep_search",
            argumentsJSON: #"{"path": "Desktop", "pattern": "raf-no-such-needle-xyz"}"#,
            allowedRoots: [])
        #expect(!noAttach.isError)
    }

    @Test("Disabled chat tools are unadvertised, refused, and persisted")
    @MainActor
    func chatToolToggles() async throws {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = ShelfModel(defaults: defaults)
        #expect(model.enabledChatTools == Set(ChatFolderTools.allToolNames))
        #expect(model.isChatToolEnabled("grep_search"))

        model.setChatToolEnabled("grep_search", enabled: false)
        model.setChatToolEnabled("system_info", enabled: false)
        #expect(!model.isChatToolEnabled("grep_search"))
        #expect(model.llmConfiguration.enabledTools == model.enabledChatTools)

        // Not advertised to the model (either backend shape).
        let names = ChatFolderTools.definitions(enabledTools: model.enabledChatTools)
            .compactMap { ($0["function"] as? [String: Any])?["name"] as? String }
        #expect(!names.contains("grep_search"))
        #expect(!names.contains("system_info"))
        #expect(names.contains("list_directory"))

        let payload = LocalLLMClient.toolRequestPayload(
            backend: .ollama, model: "m", turns: [], enabledTools: model.enabledChatTools)
        #expect((payload["tools"] as? [[String: Any]])?.count == names.count)

        // Refused at execution even if the model calls one anyway.
        let refusedFolder = await ChatFolderTools.execute(
            name: "grep_search", argumentsJSON: "{}", allowedRoots: [],
            enabledTools: model.enabledChatTools)
        #expect(refusedFolder.isError)
        #expect(refusedFolder.result.contains("disabled"))
        let refusedComputer = await ChatFolderTools.execute(
            name: "system_info", argumentsJSON: "{}", allowedRoots: [],
            enabledTools: model.enabledChatTools)
        #expect(refusedComputer.isError)

        // Choices persist; enable-all restores everything.
        let reloaded = ShelfModel(defaults: defaults)
        #expect(!reloaded.isChatToolEnabled("grep_search"))
        #expect(!reloaded.isChatToolEnabled("system_info"))
        #expect(reloaded.isChatToolEnabled("list_directory"))

        reloaded.setAllChatToolsEnabled(true)
        #expect(reloaded.enabledChatTools == Set(ChatFolderTools.allToolNames))
        let restored = ShelfModel(defaults: defaults)
        #expect(restored.isChatToolEnabled("grep_search"))
    }

    @Test("Local tool-call responses and payloads round-trip both backend shapes")
    func localToolCallShapes() {
        let ollama =
            #"{"message":{"content":"","tool_calls":[{"function":{"name":"list_directory","arguments":{"path":"."}}}]}}"#
        let ollamaStep = LocalLLMClient.parseToolStep(
            backend: .ollama, data: Data(ollama.utf8))
        #expect(ollamaStep?.toolCalls.first?.name == "list_directory")
        #expect(ollamaStep?.toolCalls.first?.argumentsJSON.contains("\"path\"") == true)
        #expect(ollamaStep?.text == nil)

        let openAI =
            #"{"choices":[{"message":{"content":null,"tool_calls":[{"id":"call_1","type":"function","function":{"name":"read_file","arguments":"{\"path\":\"a.txt\"}"}}]}}]}"#
        let openAIStep = LocalLLMClient.parseToolStep(
            backend: .lmStudio, data: Data(openAI.utf8))
        #expect(openAIStep?.toolCalls.first?.id == "call_1")
        #expect(openAIStep?.toolCalls.first?.argumentsJSON == #"{"path":"a.txt"}"#)

        let payload = LocalLLMClient.toolRequestPayload(
            backend: .ollama,
            model: "m",
            turns: [
                LLMRoundMessage(role: "system", content: "sys"),
                LLMRoundMessage(
                    role: "assistant", content: "",
                    toolCalls: [LLMToolCall(id: "call_1", name: "read_file", argumentsJSON: "{}")]),
                LLMRoundMessage(role: "tool", content: "contents", toolCallID: "call_1"),
            ])
        #expect(
            (payload["tools"] as? [[String: Any]])?.count
                == ChatFolderTools.toolNames.count + ChatComputerTools.toolNames.count)
        let messages = payload["messages"] as? [[String: Any]]
        #expect((messages?[1]["tool_calls"] as? [[String: Any]])?.first?["id"] as? String == "call_1")
        #expect(messages?[2]["role"] as? String == "tool")
        #expect(messages?[2]["tool_call_id"] as? String == "call_1")
    }

    @Test("Vision images ride only to vision-looking models, in each backend's shape")
    func visionPayloadAndGating() {
        let image = LLMImageAttachment(mimeType: "image/png", base64Data: "QUJD")
        let turn = LLMRoundMessage(role: "user", content: "bu resimde ne var", images: [image])

        // Ollama dialect: images array beside the text content.
        let ollama = LocalLLMClient.toolRequestPayload(
            backend: .ollama, model: "llava:13b", turns: [turn])
        let ollamaMessage = (ollama["messages"] as? [[String: Any]])?.first
        #expect(ollamaMessage?["images"] as? [String] == ["QUJD"])
        #expect(ollamaMessage?["content"] as? String == "bu resimde ne var")

        // OpenAI-compatible dialect: content parts with a data URI.
        let openAI = LocalLLMClient.requestPayload(
            backend: .lmStudio, model: "qwen2.5-vl:7b",
            turns: [LLMChatTurn(role: "user", content: "bu resimde ne var", images: [image])])
        let openAIMessage = (openAI["messages"] as? [[String: Any]])?.first
        let parts = openAIMessage?["content"] as? [[String: Any]]
        #expect(parts?.first?["type"] as? String == "text")
        #expect(
            (parts?.last?["image_url"] as? [String: Any])?["url"] as? String
                == "data:image/png;base64,QUJD")

        // No images: the plain string shape both dialects accept.
        let plain = LocalLLMClient.requestPayload(
            backend: .ollama, model: "llama3.1:8b",
            turns: [LLMChatTurn(role: "user", content: "hi")])
        let plainMessage = (plain["messages"] as? [[String: Any]])?.first
        #expect(plainMessage?["content"] as? String == "hi")
        #expect(plainMessage?["images"] == nil)

        // Gating: vision names keep images (last user turn only);
        // text models get none, so their requests cannot be rejected.
        #expect(LocalLLMClient.isVisionModelName("llava:13b"))
        #expect(LocalLLMClient.isVisionModelName("qwen2.5-vl:7b"))
        #expect(!LocalLLMClient.isVisionModelName("llama3.1:8b"))
        #expect(!LocalLLMClient.isVisionModelName("deepseek-r1:14b"))

        let rounds = [
            LLMRoundMessage(role: "user", content: "first", images: [image]),
            LLMRoundMessage(role: "assistant", content: "ok"),
            LLMRoundMessage(role: "user", content: "second", images: [image]),
        ]
        let textModel = LocalLLMClient.visionGatedRounds(rounds, model: "llama3.1:8b")
        #expect(textModel.allSatisfy { $0.images.isEmpty })
        let visionModel = LocalLLMClient.visionGatedRounds(rounds, model: "llava:13b")
        #expect(visionModel[0].images.isEmpty)
        #expect(visionModel[2].images == [image])
    }

    @Test("Runtime context pins the date, host, and attached territory")
    func chatRuntimeContext() {
        let block = ChatRuntimeContext.block(
            now: Date(timeIntervalSince1970: 1_700_000_000),
            attachedFolders: ["/Users/test/Desktop"],
            attachedFiles: ["/tmp/RafChatDrop-X.png"])
        #expect(block.contains("Current date/time:"))
        #expect(block.contains("ISO 8601:"))
        #expect(block.contains("macOS"))
        #expect(block.contains("/Users/test/Desktop"))
        #expect(block.contains("/tmp/RafChatDrop-X.png"))
        #expect(ChatRuntimeContext.agentGuidance.contains("Never ask the user where"))
        #expect(LocalLLMClient.systemPrompt.contains("Current date/time:"))
    }

    @Test("Sending with a folder attachment records the tool root and listing")
    @MainActor
    func chatSendWithFolderAttachment() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-chat-folder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try "folder body\n".write(
            to: tempDir.appendingPathComponent("note.txt"), atomically: true, encoding: .utf8)

        let store = ChatHistoryStore(
            fileURL: tempDir.appendingPathComponent("chat-history.json"))
        let controller = IntelligenceChatController(store: store)

        var attachment = ChatAttachment(url: tempDir)
        attachment.isExtracting = false

        // Empty base URL: the tool round fails fast with no network,
        // but the folder root/listing must still land on the message.
        let configuration = LLMConfiguration(
            backend: .ollama,
            baseURL: "",
            modelName: "test-model"
        )
        await controller.send("describe this folder", attachments: [attachment], configuration: configuration)

        #expect(controller.messages.count == 2)
        #expect(controller.messages.first?.toolRootPaths == [tempDir.standardizedFileURL.path])
        #expect(controller.messages.first?.contextText.contains("[Attached folder:") == true)
        #expect(controller.messages.first?.contextText.contains("note.txt") == true)
        #expect(controller.messages.last?.text == "__chat_error__")
    }

    @Test("Sending with an image attachment records its path and analysis context")
    @MainActor
    func chatSendWithImageAttachment() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-chat-image-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let imageURL = tempDir.appendingPathComponent("RafChatDrop-TEST.png")
        try syntheticPNG(at: imageURL)

        let store = ChatHistoryStore(
            fileURL: tempDir.appendingPathComponent("chat-history.json"))
        let controller = IntelligenceChatController(store: store)

        var attachment = ChatAttachment(url: imageURL)
        attachment.isExtracting = false
        // What the chip's extraction task would have produced.
        attachment.extractedText = await ChatAttachmentExtractor.extractText(from: imageURL)

        // Empty base URL: the reply fails, but the user message must
        // carry the path + analysis context the model needs.
        let configuration = LLMConfiguration(
            backend: .ollama, baseURL: "", modelName: "test-model")
        await controller.send(
            "bu resimde ne var", attachments: [attachment], configuration: configuration)

        #expect(controller.messages.count == 2)
        #expect(
            controller.messages.first?.attachmentPaths
                == [imageURL.standardizedFileURL.path])
        #expect(controller.messages.first?.toolRootPaths.isEmpty == true)
        #expect(controller.messages.first?.contextText.contains("[Attached image:") == true)
        #expect(
            controller.messages.first?.contextText.contains(imageURL.standardizedFileURL.path)
                == true)
        #expect(controller.messages.first?.contextText.contains("Image analysis") == true)
        #expect(controller.messages.first?.contextText.contains("analyze_image") == true)
        #expect(controller.messages.last?.text == "__chat_error__")
    }

    @Test("Model output cleanup removes leaked thought channels and think blocks")
    func modelOutputCleanup() {
        // The exact leak shape: a thought block before the answer.
        let leaked = """
            <|channel>thought
            The user asked about the folder. I should list it.
            <channel|>The folder contains 2 items.
            """
        #expect(LocalLLMClient.cleanModelOutput(leaked) == "The folder contains 2 items.")

        // Unterminated thought (still streaming): nothing after the
        // marker is shown yet.
        let partial = "Working on it<|channel>thought\nstill thinking"
        #expect(LocalLLMClient.cleanModelOutput(partial) == "Working on it")

        // Classic <think> blocks are reasoning too.
        #expect(LocalLLMClient.cleanModelOutput("<think>hidden</think>Visible") == "Visible")
        #expect(LocalLLMClient.cleanModelOutput("Shown<think>partial") == "Shown")

        // A final channel unwraps: markers gone, content kept.
        let fin = LocalLLMClient.cleanModelOutput("<|channel>final\nHello there<channel|>")
        #expect(fin.contains("Hello there"))
        #expect(!fin.contains("channel"))

        // Ordinary answers pass through untouched.
        let plain = "Here is **bold** text with <angles> and code `x < y`."
        #expect(LocalLLMClient.cleanModelOutput(plain) == plain)
    }

    @Test("Computer tools report on this Mac and refuse invalid requests")
    @MainActor
    func computerTools() async throws {
        func run(_ name: String, _ args: String) async -> (result: String, isError: Bool) {
            await ChatComputerTools.execute(name: name, argumentsJSON: args)
        }

        // Tool names are unique across both sets and all advertised.
        let allNames = ChatFolderTools.toolNames + ChatComputerTools.toolNames
        #expect(Set(allNames).count == allNames.count)
        let definitions = ChatFolderTools.definitions().compactMap {
            ($0["function"] as? [String: Any])?["name"] as? String
        }
        #expect(definitions == allNames)

        let system = await run("system_info", "{}")
        #expect(!system.isError)
        #expect(system.result.contains("macOS:"))
        #expect(system.result.contains("Memory:"))

        let disk = await run("disk_usage", "{}")
        #expect(!disk.isError)
        #expect(disk.result.contains("free of"))

        let apps = await run("list_applications", #"{"query": "Finder"}"#)
        #expect(!apps.isError)
        #expect(apps.result.contains("Finder"))

        let processes = await run("running_processes", #"{"limit": 3}"#)
        #expect(!processes.isError)
        #expect(processes.result.contains("pid"))

        let battery = await run("battery_info", "{}")
        #expect(!battery.isError)

        let network = await run("network_info", "{}")
        #expect(!network.isError || !network.result.isEmpty)

        // Folder tools route through the same executor entry point.
        let routed = await ChatFolderTools.execute(
            name: "disk_usage", argumentsJSON: "{}", allowedRoots: [])
        #expect(!routed.isError)

        let clip = await run("clipboard_read", "{}")
        #expect(!clip.isError)

        // Invalid requests are refused with an explanation, not a crash.
        let badURL = await run("open_url", #"{"url": "javascript:alert(1)"}"#)
        #expect(badURL.isError)

        let missing = await run("reveal_in_finder", #"{"path": "/nonexistent/raf-missing-xyz"}"#)
        #expect(missing.isError)

        let unknown = await run("launch_missiles", "{}")
        #expect(unknown.isError)
    }

    @Test("Reminder and calendar tools are advertised with imperative descriptions")
    func reminderCalendarToolDefinitions() {
        for name in ["create_reminder", "complete_reminder", "delete_reminder", "create_calendar_event"] {
            #expect(ChatComputerTools.toolNames.contains(name))
            #expect(ChatComputerTools.descriptions[name]?.isEmpty == false)
        }
        // The original failure: the model promised a reminder in plain
        // text because no tool existed and nothing said "call it".
        #expect(ChatComputerTools.descriptions["create_reminder"]?.contains("CALL THIS TOOL") == true)
        #expect(ChatComputerTools.descriptions["create_reminder"]?.contains("NEVER promise") == true)
        #expect(ChatComputerTools.descriptions["create_reminder"]?.contains("in_minutes") == true)
        #expect(ChatComputerTools.descriptions["schedule_notification"]?.contains("create_reminder") == true)
        #expect(ChatRuntimeContext.agentGuidance.contains("act, don't narrate"))
        #expect(ChatRuntimeContext.agentGuidance.contains("create_reminder"))

        let definitions = ChatComputerTools.definitions()
        let reminder = definitions.first {
            ($0["function"] as? [String: Any])?["name"] as? String == "create_reminder"
        }
        let parameters = (reminder?["function"] as? [String: Any])?["parameters"] as? [String: Any]
        let properties = parameters?["properties"] as? [String: Any]
        #expect((properties?["in_seconds"] as? [String: Any])?["type"] as? String == "integer")
        #expect((parameters?["required"] as? [String])?.contains("title") == true)
    }

    @Test("Flexible dates parse ISO 8601 and local clock times, reject garbage")
    func flexibleDateParsing() throws {
        #expect(ChatComputerTools.parseFlexibleDate("2026-12-13T14:30:00Z") != nil)
        #expect(ChatComputerTools.parseFlexibleDate("2026-12-13T14:30:00.500Z") != nil)
        #expect(ChatComputerTools.parseFlexibleDate("2026-12-13 14:30") != nil)
        #expect(ChatComputerTools.parseFlexibleDate("2026-12-13T14:30") != nil)
        #expect(ChatComputerTools.parseFlexibleDate("next Tuesday") == nil)
        #expect(ChatComputerTools.parseFlexibleDate("") == nil)

        let relative = try ChatComputerTools.resolveDueDate(inMinutes: nil, inSeconds: 120, dueAt: "")
        #expect(abs(relative.timeIntervalSinceNow - 120) < 5)
        let minutes = try ChatComputerTools.resolveDueDate(inMinutes: 2, inSeconds: nil, dueAt: "")
        #expect(abs(minutes.timeIntervalSinceNow - 120) < 5)
        let absolute = try ChatComputerTools.resolveDueDate(
            inMinutes: nil, inSeconds: nil, dueAt: "2026-12-13T14:30:00Z")
        #expect(absolute == ChatComputerTools.parseFlexibleDate("2026-12-13T14:30:00Z"))
        #expect(throws: Error.self) {
            try ChatComputerTools.resolveDueDate(inMinutes: nil, inSeconds: nil, dueAt: "")
        }
        #expect(throws: Error.self) {
            try ChatComputerTools.resolveDueDate(inMinutes: nil, inSeconds: nil, dueAt: "whenever")
        }
    }

    @Test("Reminder tools refuse invalid requests before touching EventKit")
    func reminderToolValidation() async {
        func run(_ name: String, _ args: String) async -> (result: String, isError: Bool) {
            await ChatComputerTools.execute(name: name, argumentsJSON: args)
        }

        // No timing at all: must refuse (and explain), not silently
        // promise a reminder that will never fire.
        let noTiming = await run("create_reminder", #"{"title": "Toplantı"}"#)
        #expect(noTiming.isError)
        #expect(noTiming.result.contains("in_minutes"))

        let noTitle = await run("create_reminder", #"{"in_minutes": 2}"#)
        #expect(noTitle.isError)

        let past = await run(
            "create_reminder", #"{"title": "Geçmiş", "due_at": "2020-01-01T10:00:00Z"}"#)
        #expect(past.isError)

        let noTarget = await run("complete_reminder", "{}")
        #expect(noTarget.isError)
        let noTargetDelete = await run("delete_reminder", "{}")
        #expect(noTargetDelete.isError)

        let badEvent = await run(
            "create_calendar_event", #"{"title": "Toplantı", "start_at": "yarın"}"#)
        #expect(badEvent.isError)

        let noNotificationTiming = await run("schedule_notification", #"{"title": "Merhaba"}"#)
        #expect(noNotificationTiming.isError)
    }

    @Test("Attachment extractor reads text files and truncates long content")
    func attachmentExtractor() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("raf-attachment-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let textURL = tempDir.appendingPathComponent("note.txt")
        try "hello attachment".write(to: textURL, atomically: true, encoding: .utf8)
        #expect(await ChatAttachmentExtractor.extractText(from: textURL) == "hello attachment")

        let longURL = tempDir.appendingPathComponent("long.txt")
        try String(repeating: "a", count: ChatAttachmentExtractor.maximumCharacters + 25)
            .write(to: longURL, atomically: true, encoding: .utf8)
        let extracted = await ChatAttachmentExtractor.extractText(from: longURL)
        #expect(extracted.count == ChatAttachmentExtractor.maximumCharacters)

        let unsupportedURL = tempDir.appendingPathComponent("mystery.rafxyz")
        try Data([0, 1, 2, 3]).write(to: unsupportedURL)
        #expect(await ChatAttachmentExtractor.extractText(from: unsupportedURL) == "")
    }

    @Test("Local LLM payloads, endpoints, and replies are shaped per backend")
    func localLLMPayloads() {
        let turns = [
            LLMChatTurn(role: "user", content: "hello"),
            LLMChatTurn(role: "assistant", content: "hi"),
        ]

        let ollamaPayload = LocalLLMClient.requestPayload(
            backend: .ollama,
            model: "llama3.1",
            turns: turns
        )
        #expect(ollamaPayload["model"] as? String == "llama3.1")
        #expect(ollamaPayload["stream"] as? Bool == false)
        let ollamaMessages = ollamaPayload["messages"] as? [[String: String]]
        #expect(ollamaMessages?.first?["role"] == "user")
        #expect(ollamaMessages?.last?["content"] == "hi")

        let openAIPayload = LocalLLMClient.requestPayload(
            backend: .lmStudio,
            model: "local-model",
            turns: turns
        )
        #expect(openAIPayload["model"] as? String == "local-model")
        #expect((openAIPayload["messages"] as? [[String: String]])?.count == 2)

        let ollamaConfig = LLMConfiguration(
            backend: .ollama,
            baseURL: "http://localhost:11434/",
            modelName: ""
        )
        #expect(
            LocalLLMClient.endpointURL(configuration: ollamaConfig, chatPath: true)?.absoluteString
                == "http://localhost:11434/api/chat"
        )
        #expect(
            LocalLLMClient.endpointURL(configuration: ollamaConfig, chatPath: false)?.absoluteString
                == "http://localhost:11434/api/tags"
        )

        let lmStudioConfig = LLMConfiguration(
            backend: .lmStudio,
            baseURL: "http://localhost:1234/v1/chat/completions",
            modelName: ""
        )
        #expect(
            LocalLLMClient.endpointURL(configuration: lmStudioConfig, chatPath: true)?.absoluteString
                == "http://localhost:1234/v1/chat/completions"
        )

        let ollamaReply = Data(#"{"message":{"content":"  hello from ollama  "}}"#.utf8)
        #expect(LocalLLMClient.parseReply(backend: .ollama, data: ollamaReply) == "hello from ollama")

        let openAIReply = Data(
            #"{"choices":[{"message":{"content":" hello from lm studio "}}]}"#.utf8
        )
        #expect(
            LocalLLMClient.parseReply(backend: .lmStudio, data: openAIReply)
                == "hello from lm studio"
        )

        let ollamaTags = Data(#"{"models":[{"name":"llama3.1"},{"name":"phi3"}]}"#.utf8)
        #expect(LocalLLMClient.parseModelList(backend: .ollama, data: ollamaTags) == "llama3.1")

        let openAIModels = Data(#"{"data":[{"id":"first-model"},{"id":"second"}]}"#.utf8)
        #expect(LocalLLMClient.parseModelList(backend: .openAICompatible, data: openAIModels) == "first-model")
    }

    @Test("Balanced closed widgets keep wing counts within one of each other")
    @MainActor
    func balancedClosedWidgets() {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = ShelfModel(defaults: defaults)
        model.setShowMusicWhenClosed(true)
        model.setClosedWidgetWing(.music, wing: .left)
        model.setClosedWidgetWing(.battery, wing: .left)
        model.setClosedWidgetEnabled(.music, enabled: true)
        model.setClosedWidgetEnabled(.battery, enabled: true)

        // 2-vs-0 splits to 1-vs-1.
        let balanced = model.balancedClosedWidgets(
            hasItems: false,
            hasTimer: false,
            hasMusic: true,
            hasCalendar: false,
            batteryPercent: 70,
            isCharging: true,
            includeActivities: true
        )
        #expect(balanced.left.count == 1)
        #expect(balanced.right.count == 1)

        // 1-vs-3 (items left; timer, music, battery right) rebalances
        // to 2-vs-2 by moving the right wing's notch-adjacent widget
        // (timer) to the left wing.
        model.setClosedWidgetWing(.music, wing: .right)
        model.setClosedWidgetWing(.battery, wing: .right)
        model.setClosedWidgetWing(.items, wing: .left)
        model.setClosedWidgetWing(.timer, wing: .right)
        model.setClosedWidgetEnabled(.items, enabled: true)
        model.setClosedWidgetEnabled(.timer, enabled: true)

        let rebalanced = model.balancedClosedWidgets(
            hasItems: true,
            hasTimer: true,
            hasMusic: true,
            hasCalendar: false,
            batteryPercent: 70,
            isCharging: true,
            includeActivities: true
        )
        #expect(rebalanced.left == [.items, .timer])
        #expect(rebalanced.right == [.music, .battery])

        // A one-widget difference is already balanced: nothing moves.
        let steady = model.balancedClosedWidgets(
            hasItems: true,
            hasTimer: true,
            hasMusic: true,
            hasCalendar: false,
            batteryPercent: 70,
            isCharging: false,
            includeActivities: false
        )
        #expect(steady.left == [.items])
        #expect(steady.right == [.timer, .music])
    }

    @Test("Model picker lists every advertised model and swaps sibling endpoints")
    func localLLMModelList() {
        let ollamaTags = Data(
            #"{"models":[{"name":"llama3.1"},{"name":""},{"name":"  "},{"name":"phi3:latest"}]}"#.utf8
        )
        #expect(
            LocalLLMClient.parseModelNames(backend: .ollama, data: ollamaTags)
                == ["llama3.1", "phi3:latest"]
        )

        let openAIModels = Data(#"{"data":[{"id":"first-model"},{"id":"second"},{"id":""}]}"#.utf8)
        #expect(
            LocalLLMClient.parseModelNames(backend: .openAICompatible, data: openAIModels)
                == ["first-model", "second"]
        )
        #expect(LocalLLMClient.parseModelNames(backend: .lmStudio, data: Data("nope".utf8)).isEmpty)

        // Base URL pasted with the full chat endpoint: the model-list
        // request swaps to the sibling endpoint, and vice versa.
        let lmStudioChatBase = LLMConfiguration(
            backend: .lmStudio,
            baseURL: "http://localhost:1234/v1/chat/completions",
            modelName: ""
        )
        #expect(
            LocalLLMClient.endpointURL(configuration: lmStudioChatBase, chatPath: false)?.absoluteString
                == "http://localhost:1234/v1/models"
        )

        let lmStudioListBase = LLMConfiguration(
            backend: .lmStudio,
            baseURL: "http://localhost:1234/v1/models",
            modelName: ""
        )
        #expect(
            LocalLLMClient.endpointURL(configuration: lmStudioListBase, chatPath: true)?.absoluteString
                == "http://localhost:1234/v1/chat/completions"
        )

        let ollamaChatBase = LLMConfiguration(
            backend: .ollama,
            baseURL: "http://localhost:11434/api/chat",
            modelName: ""
        )
        #expect(
            LocalLLMClient.endpointURL(configuration: ollamaChatBase, chatPath: false)?.absoluteString
                == "http://localhost:11434/api/tags"
        )

        let ollamaListBase = LLMConfiguration(
            backend: .ollama,
            baseURL: "http://localhost:11434/api/tags/",
            modelName: ""
        )
        #expect(
            LocalLLMClient.endpointURL(configuration: ollamaListBase, chatPath: true)?.absoluteString
                == "http://localhost:11434/api/chat"
        )
    }

    @Test("Chat backend and per-backend LLM settings persist")
    @MainActor
    func chatBackendPersistence() {
        let suiteName = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let model = ShelfModel(defaults: defaults)
        #expect(model.chatBackend == .appleIntelligence)
        #expect(model.llmConfiguration.backend == .appleIntelligence)

        model.setChatBackend(.ollama)
        #expect(model.llmBaseURL == "http://localhost:11434")
        #expect(model.llmModelName == "")
        model.setLLMBaseURL("http://127.0.0.1:11434")
        model.setLLMModelName("llama3.1")

        model.setChatBackend(.lmStudio)
        #expect(model.llmBaseURL == "http://localhost:1234")
        #expect(model.llmModelName == "")

        model.setChatBackend(.ollama)
        #expect(model.llmBaseURL == "http://127.0.0.1:11434")
        #expect(model.llmModelName == "llama3.1")
        #expect(
            model.llmConfiguration
                == LLMConfiguration(
                    backend: .ollama,
                    baseURL: "http://127.0.0.1:11434",
                    modelName: "llama3.1"
                )
        )

        let reloaded = ShelfModel(defaults: defaults)
        #expect(reloaded.chatBackend == .ollama)
        #expect(reloaded.llmBaseURL == "http://127.0.0.1:11434")
        #expect(reloaded.llmModelName == "llama3.1")
    }
}
