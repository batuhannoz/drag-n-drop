import AppKit
import ApplicationServices
import Carbon
import Combine
import Quartz
import QuartzCore
import SwiftUI
import UserNotifications

/// Owns the floating island panel, the status bar item, and the hover monitor.
@MainActor
final class ShelfController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private static var openAnimation: Animation { RafAnimation.surfaceOpen }
    // Critically damped so the island settles at the notch size instead of
    // disappearing while still slightly too wide.
    private static var closeAnimation: Animation { RafAnimation.surfaceClose }
    private static let closeDuration = Duration.milliseconds(400)
    private static let addedItemKeepAlive: TimeInterval = 1.0

    private let model = ShelfModel()
    private let nowPlaying = NowPlayingController()
    private let timer = ShelfTimerController()
    private let clipboard = ClipboardHistoryController()
    private let activities = ClosedIslandController()
    private let chat = IntelligenceChatController()
    private let notepad = NotepadStore()
    private let panel = ShelfPanel()
    /// Created lazily in `start()` so its model subscriptions begin
    /// with the rest of the app lifecycle.
    private lazy var dropRing = DropRingController(model: model)

    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?

    private var hotkeyManager: GlobalHotkeyManager?
    private var keyMonitor: Any?
    private var statusItem: NSStatusItem?
    private var pollTimer: Timer?
    private var cancellables: Set<AnyCancellable> = []
    private var screenObserver: NSObjectProtocol?
    private var menuObservers: [NSObjectProtocol] = []

    private var quickLookURLs: [URL] = []
    private var activeScreen: NSScreen?
    private var lastInsideDate = Date.distantPast
    private var keepAliveUntil: Date?
    private var previousItemIDs: Set<String> = []
    private var transitionGate = PanelTransitionGate()
    private var isHiding = false
    private var suppressReopen = false
    private var isTrackingMenu = false
    private var isStarted = false
    private var isFullScreenActive = false
    private var lastFullScreenCheck = Date.distantPast
    private var isIslandCatVisible = false
    private var wasChatResponding = false
    private var presentationTimer: Timer?
    private var lastPresentationCheck = Date.distantPast
    private var updateCheckTimer: Timer?
    private var isInstallingUpdate = false

    /// Manual status-menu override for presentation mode. `.none` follows
    /// the automatic mirroring detection (when the pref allows it).
    private enum PresentationOverride {
        case none
        case forceOn
        case forceOff
    }

    private var presentationOverride: PresentationOverride = .none

    // MARK: - Lifecycle

    func start() {
        guard !isStarted else { return }
        isStarted = true

        timer.onFinish = { [weak self] in
            guard let self else { return }
            // Finishing can drop `hasTimer` just like deleting does.
            // Resize synchronously even while hiding (`showPanel` bails
            // out then), or the window stays one bar taller than the
            // content and leaves a gap at the top on the next shrink.
            self.updatePanelSize(animated: false)
            self.model.showToast(self.model.strings.timerFinished, symbol: "timer")
            self.notifyUser(title: self.model.strings.timerFinished)
            self.showPanel(on: self.preferredScreen(), keepAlive: 4)
        }

        timer.onPomodoroPhaseChange = { [weak self] phase, _ in
            guard let self else { return }
            let text =
                phase == .breakTime
                ? self.model.strings.pomodoroFocusDone
                : self.model.strings.pomodoroBreakDone
            updatePanelSize(animated: false)
            model.showToast(text, symbol: phase == .breakTime ? "cup.and.saucer.fill" : "bolt.fill")
            notifyUser(title: text)
            showPanel(on: preferredScreen(), keepAlive: 4)
        }

        _ = dropRing
        configurePanel()
        configureStatusItem()
        configureHotkey()
        configureKeyMonitor()
        observeModel()
        observeScreens()
        observeMenus()
        nowPlaying.start()
        clipboard.start()
        activities.setCalendarLookahead(minutes: model.calendarLookaheadMinutes)
        if model.isClosedWidgetEnabled(.calendar) {
            activities.requestCalendarAccessIfNeeded()
        }
        syncSystemStatsSampling()
        activities.start()
        startPolling()
        refreshPresentationState(force: true)

        if !model.hasCompletedOnboarding {
            presentOnboarding()
        }

        if UpdateChecker.automaticCheckDue {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(5))
                self?.checkForUpdate(manual: false)
            }
        }

        // Keep checking while the app stays open: every 6 hours a
        // found update either installs silently (opted in) or asks.
        let updateTimer = Timer(timeInterval: 6 * 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkForUpdate(manual: false)
            }
        }
        RunLoop.main.add(updateTimer, forMode: .common)
        updateCheckTimer = updateTimer
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil
        presentationTimer?.invalidate()
        presentationTimer = nil
        updateCheckTimer?.invalidate()
        updateCheckTimer = nil

        cancellables.removeAll()
        nowPlaying.stop()
        clipboard.stop()
        activities.stop()
        timer.reset()
        hotkeyManager?.unregister()
        hotkeyManager = nil

        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }

        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }

        for observer in menuObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        menuObservers.removeAll()
        isTrackingMenu = false

        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItem = nil

        transitionGate.begin()
        isHiding = false
        model.isExpanded = false
        panel.ignoresMouseEvents = true
        panel.orderOut(nil)
        isStarted = false
    }

    /// Presents the island once at launch, then lets the hover behavior take over.
    func showInitially() {
        showPanel(on: preferredScreen(), keepAlive: 5)
    }

    // MARK: - Setup

    private func configurePanel() {
        let hostingView = FirstMouseHostingView(
            rootView: ShelfView(
                model: model,
                nowPlaying: nowPlaying,
                timer: timer,
                clipboard: clipboard,
                activities: activities,
                chat: chat,
                notepad: notepad,
                onAddFiles: { [weak self] in
                    self?.presentOpenPanel()
                },
                onQuickLook: { [weak self] item in
                    self?.presentQuickLook(for: [item])
                },
                onShare: { [weak self] items in
                    self?.presentSharePicker(for: items.map(\.url))
                },
                onStartTimer: { [weak self] minutes in
                    self?.startTimer(minutes: minutes)
                },
                onStartPomodoro: { [weak self] in
                    self?.startPomodoro()
                },
                onSelectTab: { [weak self] tab in
                    self?.selectTab(tab)
                },
                onShowSettings: { [weak self] in
                    self?.presentSettings()
                },
                onToggleMediaBar: { [weak self] in
                    self?.toggleMediaBar()
                },
                onResetTimer: { [weak self] in
                    self?.resetTimer()
                }
            )
        )
        hostingView.sizingOptions = []
        hostingView.registerForDraggedTypes([.fileURL, .png, .tiff, .string])
        hostingView.dropRingController = dropRing
        hostingView.onDropTargetedChanged = { [weak self] targeted in
            self?.model.isDropTargeted = targeted
        }
        hostingView.onPlainDrop = { [weak self] info in
            guard let self else { return false }
            let urls = self.dropRing.fileURLs(in: info)
            if !urls.isEmpty {
                self.model.add(urls: urls)
                return true
            }
            if let image = NSImage(pasteboard: info.draggingPasteboard) {
                self.model.addDroppedImage(image)
                return true
            }
            if let text = info.draggingPasteboard.string(forType: .string), !text.isEmpty {
                self.model.addDroppedText(text)
                return true
            }
            return false
        }

        panel.contentView = hostingView

        if let screen = preferredScreen() {
            activeScreen = screen
            updateScreenMetrics(on: screen)
            let size = currentWindowSize()
            panel.setContentSize(size)

            let frame = panelFrame(size: size, on: screen)
            panel.setFrame(frame, display: false)
        }
    }

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = item.button {
            let image = NSImage(systemSymbolName: "tray.full", accessibilityDescription: "Raf")
            image?.isTemplate = true
            button.image = image
            button.target = self
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Raf"
        }

        statusItem = item
    }

    private func configureHotkey() {
        let manager = GlobalHotkeyManager(
            onTrigger: { [weak self] in
                self?.togglePanel()
            },
            onQuickPaste: { [weak self] in
                self?.quickPasteLatestText()
            }
        )
        manager.setEnabled(model.globalHotkeyEnabled)
        manager.setQuickPasteEnabled(model.quickPasteEnabled)
        hotkeyManager = manager
    }

    private func configureKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }

            // While a text field (e.g. the intelligence chat input) has
            // focus, keystrokes belong to the text editor — never to the
            // shelf. Without this guard, Space opened Quick Look instead
            // of typing a space.
            let responder = event.window?.firstResponder ?? self.panel.firstResponder
            let isTextEditing = responder is NSTextView || responder is NSTextField

            if isTextEditing {
                // Cmd+A/C/X/V/Z often never reach the field editor in a
                // non-activating panel without an Edit menu (no main menu
                // to claim the key equivalent), so route the common
                // editing shortcuts to the first responder explicitly.
                if event.modifierFlags.contains(.command) {
                    let selector: Selector? =
                        switch event.keyCode {
                        case 0: Selector("selectAll:")  // Cmd+A
                        case 8: Selector("copy:")  // Cmd+C
                        case 7: Selector("cut:")  // Cmd+X
                        case 9: Selector("paste:")  // Cmd+V
                        case 6: event.modifierFlags.contains(.shift) ? Selector("redo:") : Selector("undo:")  // Cmd+Z / Cmd+Shift+Z
                        default: nil
                        }
                    if let selector,
                        NSApp.sendAction(selector, to: responder, from: event.window ?? self.panel)
                    {
                        return nil
                    }
                }
                return event
            }

            // Cmd+Z restores the most recently removed shelf item(s). Text
            // fields handled above keep their own undo untouched.
            if event.keyCode == 6,
                event.modifierFlags.contains(.command),
                !event.modifierFlags.contains(.shift),
                self.panel.isVisible,
                self.model.undoLastRemoval()
            {
                return nil
            }

            // Spacebar triggers Quick Look when the shelf panel is open.
            if event.keyCode == 49, self.panel.isVisible, self.model.isExpanded {
                let targets =
                    self.model.selectedItems.isEmpty
                    ? self.model.items.prefix(1).map { $0 }
                    : self.model.selectedItems
                if !targets.isEmpty {
                    self.presentQuickLook(for: targets)
                    return nil
                }
            }
            return event
        }
    }

    private func observeModel() {
        previousItemIDs = Set(model.items.map(\.id))

        model.$items
            .dropFirst()
            .sink { [weak self] items in
                MainActor.assumeIsolated {
                    self?.handleItemsChange(items)
                }
            }
            .store(in: &cancellables)

        // A toast must be visible below the notch even while the
        // island is collapsed — the eyedropper flow fires one after
        // the island already hid during color picking, and quick
        // paste/timer toasts can fire with no peek widgets at all.
        // Deferred one turn like `resizePanelSoon`: this sink emits
        // before `toast` is stored, so a synchronous sync would read
        // the old (nil) value and leave the panel ordered out. The
        // same sync also hides the panel again when the toast
        // expires, unless real peek widgets keep it up.
        model.$toast
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    DispatchQueue.main.async { [weak self] in
                        MainActor.assumeIsolated {
                            self?.syncCollapsedPeekVisibility()
                        }
                    }
                }
            }
            .store(in: &cancellables)

        // Drive the intelligence wing indicator from the chat's
        // responding transitions: working while a request runs, a
        // brief finished animation when it ends (plus the optional
        // completion sound, success only).
        // Claude Code has no notification for "working", so look at its
        // session files every couple of seconds.
        Timer.publish(every: 1.5, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let busy = self.model.claudeCodeActivityEnabled && ClaudeCode.hasBusySession()
                    if self.model.setClaudeCodeBusy(busy), self.model.intelligenceCompletionSoundEnabled {
                        self.playIntelligenceCompletionSound()
                    }
                }
            }
            .store(in: &cancellables)

        chat.$isResponding
            .dropFirst()
            .sink { [weak self] responding in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if responding && !self.wasChatResponding {
                        self.wasChatResponding = true
                        self.model.beginIntelligenceRequest()
                    } else if !responding && self.wasChatResponding {
                        self.wasChatResponding = false
                        let succeeded = self.chat.lastRequestSucceeded ?? false
                        self.model.finishIntelligenceRequest(succeeded: succeeded)
                        if succeeded && self.model.intelligenceCompletionSoundEnabled {
                            self.playIntelligenceCompletionSound()
                        }
                    }
                }
            }
            .store(in: &cancellables)

        // The indicator entering/leaving a wing changes the closed
        // island's width and peek visibility. Deferred like the
        // other height sinks (emit-before-store), and the final
        // clear waits a beat so the wings can morph shut before
        // the panel orders out.
        model.$intelligenceWingActivity
            .dropFirst()
            .sink { [weak self] activity in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if activity == .none {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                            MainActor.assumeIsolated {
                                self?.syncCollapsedPeekVisibility()
                            }
                        }
                    } else {
                        self.resizePanelSoon(animated: false) { [weak self] in
                            self?.syncCollapsedPeekVisibility()
                        }
                    }
                }
            }
            .store(in: &cancellables)

        model.$selectedIDs
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    // Deferred like the item changes below: the sink
                    // fires before `selectedIDs` is stored, so a
                    // synchronous resize would target the previous
                    // selection-bar height and clip the bar.
                    self?.resizePanelSoon(animated: true)
                }
            }
            .store(in: &cancellables)

        model.$showMusicWhenClosed
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        model.$hideWhenFullScreen
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshFullScreenState(force: true)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        model.$hideDuringPresentation
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.refreshPresentationState(force: true)
                }
            }
            .store(in: &cancellables)

        // View/sort/group changes alter the list height (grid cells and
        // section headers), so the window must follow — animated, in-step
        // with the SwiftUI height animation.
        model.$shelfViewMode
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.resizePanelSoon(animated: true)
                }
            }
            .store(in: &cancellables)
        model.$shelfGroupMode
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.resizePanelSoon(animated: true)
                }
            }
            .store(in: &cancellables)
        model.$shelfSortMode
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.resizePanelSoon(animated: true)
                }
            }
            .store(in: &cancellables)

        // The drop area reopening itself (a file was added while it was
        // closed) must resize the window too; the header toggle resizes
        // synchronously and this becomes a no-op for it.
        model.$isClipboardHistoryVisible
            .merge(with: model.$isNotepadVisible, model.$isIntelligenceChatVisible)
            .dropFirst(3)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.resizePanelSoon(animated: false)
                }
            }
            .store(in: &cancellables)

        model.$isDropAreaVisible
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.resizePanelSoon(animated: true)
                }
            }
            .store(in: &cancellables)

        // Dragging the intelligence area's bottom edge streams height
        // changes; the window follows instantly, without animation.
        model.$intelligenceChatHeight
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.resizePanelSoon(animated: false)
                }
            }
            .store(in: &cancellables)

        model.$globalHotkeyEnabled
            .dropFirst()
            .sink { [weak self] enabled in
                MainActor.assumeIsolated {
                    self?.hotkeyManager?.setEnabled(enabled)
                }
            }
            .store(in: &cancellables)

        model.$quickPasteEnabled
            .dropFirst()
            .sink { [weak self] enabled in
                MainActor.assumeIsolated {
                    self?.hotkeyManager?.setQuickPasteEnabled(enabled)
                }
            }
            .store(in: &cancellables)

        nowPlaying.$items
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        timer.$remainingSeconds
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        // Closed-island personalization changes only affect the collapsed
        // peek and the window width, so a deferred resize is safe here.
        model.$closedWidgetsEnabled
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    if self?.model.isClosedWidgetEnabled(.calendar) == true {
                        self?.activities.requestCalendarAccessIfNeeded()
                    }
                    self?.syncSystemStatsSampling()
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        model.$closedWidgetWings
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        model.$closedWidgetOrder
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        model.$closedIslandLayoutMode
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        model.$closedWingWidth
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        model.$closedWingPadding
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        model.$closedWidgetSpacing
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        model.$closedIslandHeight
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        model.$batteryLowThreshold
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        model.$batteryOnlyWhenChargingOrLow
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        model.$batteryShowPercentText
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        model.$closedActivitiesCanOpenPeek
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        model.$calendarLookaheadMinutes
            .dropFirst()
            .sink { [weak self] minutes in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.activities.setCalendarLookahead(minutes: minutes)
                    if self.model.isClosedWidgetEnabled(.calendar) {
                        self.activities.requestCalendarAccessIfNeeded()
                    }
                    self.updatePanelSize(animated: false)
                    self.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        // Restart system-stat sampling at the new cadence (no-op
        // while sampling is off or the interval didn't move).
        model.$systemStatsRefreshInterval
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.syncSystemStatsSampling()
                }
            }
            .store(in: &cancellables)

        activities.$batteryPercent
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        activities.$isCharging
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)

        activities.$nextEventStart
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: false)
                    self?.syncCollapsedPeekVisibility()
                }
            }
            .store(in: &cancellables)
    }

    private func handleItemsChange(_ items: [ShelfItem]) {
        let currentIDs = Set(items.map(\.id))
        let hasNewItems = !currentIDs.subtracting(previousItemIDs).isEmpty
        previousItemIDs = currentIDs

        if hasNewItems {
            extendKeepAlive(for: Self.addedItemKeepAlive)
        }

        // Deferred, like the other height-changing sinks: this sink
        // fires while `items` still holds the *previous* array, so a
        // synchronous `updatePanelSize` resized the window to the old
        // item count. Adding a file (paste button, drop, screenshot,
        // …) then left the window at the old height while the SwiftUI
        // island animated taller inside it — the bottom (footer/toast)
        // was clipped by the window edge until some later resize.
        // Reading the model one runloop turn later sees the new count
        // (plus any drop-area reopen from the same `add`), and the
        // window animation lands in step with the content.
        resizePanelSoon(animated: true) { [weak self] in
            self?.syncCollapsedPeekVisibility()
        }
    }

    private var shouldPeekWhenCollapsed: Bool {
        let wings = balancedClosedWidgets()
        return !wings.left.isEmpty || !wings.right.isEmpty
    }

    /// The collapsed panel stays on screen for peek widgets — and
    /// for an active toast, which drops below the notch in the
    /// window's transparent space — and for the island cat. The cat
    /// term matters when neither wing holds an icon: without it the
    /// panel is ordered out, so the cat (and the empty wings
    /// `ShelfView` opens for it) would stroll invisibly. The toast
    /// term keeps the panel front (see the `$toast` sink) and stops
    /// `hidePanel` from ordering it out mid-toast; expiry re-syncs
    /// and hides it again when nothing else needs the peek.
    /// Presentation mode still wins (checked first in
    /// `syncCollapsedPeekVisibility`).
    private var shouldShowCollapsedPeek: Bool {
        (shouldPeekWhenCollapsed || model.toast != nil || isIslandCatVisible)
            && !(model.hideWhenFullScreen && isFullScreenActive)
    }

    private func syncCollapsedPeekVisibility() {
        // Presentation mode hides the whole island, peek included.
        if model.isPresentationActive {
            if panel.isVisible, !model.isExpanded {
                panel.orderOut(nil)
            }
            return
        }

        guard isStarted, !model.isExpanded, !isHiding else { return }

        if shouldShowCollapsedPeek {
            if !panel.isVisible {
                if let screen = activeScreen ?? preferredScreen() {
                    activeScreen = screen
                    updateScreenMetrics(on: screen)
                    panel.ignoresMouseEvents = true
                    panel.alphaValue = 1
                    panel.setFrame(panelFrame(size: currentWindowSize(), on: screen), display: false)
                    panel.orderFrontRegardless()
                }
            }
        } else if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    /// The tiny "done" pop for a finished intelligence response.
    /// Only called when the user enabled it in Settings.
    private func playIntelligenceCompletionSound() {
        let sound = NSSound(named: "Pop")
        sound?.volume = 0.7
        sound?.play()
    }

    /// Keeps the island visible for a moment after a new item is added, even
    /// if the pointer has already left the island.
    private func extendKeepAlive(for duration: TimeInterval) {
        let deadline = Date().addingTimeInterval(duration)

        if let existing = keepAliveUntil {
            keepAliveUntil = max(existing, deadline)
        } else {
            keepAliveUntil = deadline
        }

        lastInsideDate = Date()
    }

    private func observeScreens() {
        NotificationCenter.default.addObserver(
            forName: .rafIslandCatVisibilityChanged,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let visible = (note.object as? Bool) ?? false
            Task { @MainActor [weak self] in
                guard let self, self.isIslandCatVisible != visible else { return }
                self.isIslandCatVisible = visible
                // `currentClosedIslandWidth` reads the flag above, so
                // resize first: with no wing icons, the cat's open
                // wings are what give the window its width.
                self.updatePanelSize(animated: false)
                if visible {
                    // Bring the panel front so the cat and its wings
                    // are actually seen, even with no peek widgets.
                    // (If a hide animation or presentation mode is in
                    // flight, its completion re-syncs and spots the
                    // cat via `shouldShowCollapsedPeek`.)
                    self.syncCollapsedPeekVisibility()
                } else {
                    // Let the empty wings morph shut (0.25s in
                    // ShelfView) before ordering out, instead of
                    // vanishing in one frame.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                        MainActor.assumeIsolated {
                            self?.syncCollapsedPeekVisibility()
                        }
                    }
                }
            }
        }

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleScreenChange()
            }
        }
    }

    private func observeMenus() {
        let center = NotificationCenter.default

        menuObservers = [
            center.addObserver(
                forName: NSMenu.didBeginTrackingNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.isTrackingMenu = true
                }
            },
            center.addObserver(
                forName: NSMenu.didEndTrackingNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.isTrackingMenu = false
                }
            },
        ]
    }

    private func startPolling() {
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollMouse()
            }
        }

        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer

        let presentationTimer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshPresentationState()
            }
        }
        RunLoop.main.add(presentationTimer, forMode: .common)
        self.presentationTimer = presentationTimer
    }

    // MARK: - Hover behavior

    private func pollMouse() {
        guard isStarted, !isHiding else { return }

        if model.isPresentationActive { return }

        refreshFullScreenState()

        let mouseLocation = NSEvent.mouseLocation
        guard let screen = hoverScreen(containing: mouseLocation) else { return }

        let isMouseButtonDown = (NSEvent.pressedMouseButtons & 1) != 0
        if !isMouseButtonDown { idleDragChangeCount = NSPasteboard(name: .drag).changeCount }
        let isInHotZone = hotZone(on: screen, expandedForDrag: isMouseButtonDown).contains(mouseLocation)

        if !isInHotZone {
            suppressReopen = false
        }

        guard panel.isVisible && model.isExpanded else {
            guard !suppressReopen, isInHotZone else { return }
            if isMouseButtonDown, isDraggingFiles { selectTab(.files) }
            showPanel(on: screen)
            return
        }

        if isTrackingMenu || QLPreviewPanel.shared().isVisible {
            lastInsideDate = Date()
            return
        }

        let isInsideBubble = currentBubbleRect().insetBy(dx: -6, dy: -6).contains(mouseLocation)

        // Only the island itself should catch clicks; the transparent padding
        // around it must stay click-through.
        panel.ignoresMouseEvents = !isInsideBubble

        if isInsideBubble || isInHotZone || isMouseButtonDown {
            lastInsideDate = Date()
            return
        }

        let graceEnd = keepAliveUntil ?? .distantPast
        let hasLeftLongEnough = Date().timeIntervalSince(lastInsideDate) > 0.08

        if Date() >= graceEnd, hasLeftLongEnough {
            hidePanel()
        }
    }

    /// A drag that started after the last one ended and carries files.
    /// The drag pasteboard keeps its content afterwards, so a held
    /// button alone would also match ordinary clicks and text selection.
    private var isDraggingFiles: Bool {
        let pasteboard = NSPasteboard(name: .drag)
        return pasteboard.changeCount != idleDragChangeCount
            && pasteboard.types?.contains(.fileURL) == true
    }
    private var idleDragChangeCount = NSPasteboard(name: .drag).changeCount

    /// The notch, or an expanded top-center target while dragging a file.
    private func hotZone(on screen: NSScreen, expandedForDrag: Bool) -> NSRect {
        let size = compactSize(on: screen)
        // While dragging, the hot zone is the whole island as drawn —
        // a crowded closed island is wider than the shelf, and its
        // outer widgets must still count as "over the island".
        let width =
            expandedForDrag
            ? ShelfLayout.expandedWindowWidth(closedWidth: currentClosedIslandWidth())
            : size.width
        let height = expandedForDrag ? max(size.height + 24, 56) : size.height

        return NSRect(
            x: screen.frame.midX - (width / 2),
            y: screen.frame.maxY - height,
            width: width,
            height: height
        )
    }

    /// The fully expanded island rectangle. The window is taller than
    /// the island by the reserved toast strip below it; that strip is
    /// not part of the bubble, so hover/clicks there stay click-through.
    private func currentBubbleRect() -> NSRect {
        guard let screen = activeScreen else { return .zero }

        let size = currentWindowSize()
        let islandHeight = size.height - ShelfLayout.toastReservedHeight

        // The window may be wider than the open island (crowded closed
        // wings); only the island itself counts.
        let width = min(size.width, ShelfLayout.expandedWidth)

        return NSRect(
            x: screen.frame.midX - (width / 2),
            y: screen.frame.maxY - islandHeight,
            width: width,
            height: islandHeight
        )
    }

    private func currentWindowSize() -> CGSize {
        ShelfLayout.windowSize(
            forItemCount: model.items.count,
            topInset: model.topInset,
            mediaCount: model.isMediaBarVisible && model.activeTab == .files ? nowPlaying.items.count : 0,
            hasTimer: timer.isActive,
            hasSelection: model.hasMultipleSelection && model.activeTab == .files,
            hasClipboard: model.isClipboardHistoryVisible,
            hasIntelligenceChat: model.isIntelligenceChatVisible,
            hasDropArea: model.activeTab == .files,
            hasNotepad: model.isNotepadVisible,
            intelligenceChatHeight: model.intelligenceChatHeight,
            closedWidth: currentClosedIslandWidth(),
            viewMode: model.shelfViewMode,
            groupCount: model.displayGroupHeaderCount,
            hasFooter: model.activeTab == .files
        )
    }

    /// CPU/memory/network sampling only runs while at least one of the
    /// opt-in system widgets is enabled in the closed island.
    private func syncSystemStatsSampling() {
        let enabled =
            model.isClosedWidgetEnabled(.cpu)
            || model.isClosedWidgetEnabled(.memory)
            || model.isClosedWidgetEnabled(.network)
        activities.setSystemStatsEnabled(
            enabled, refreshInterval: model.systemStatsRefreshInterval.seconds)
    }

    /// Enabled, available closed-island widgets for both wings, balanced so
    /// one side never holds multiple widgets while the other is empty.
    private func balancedClosedWidgets() -> (left: [ClosedIslandWidget], right: [ClosedIslandWidget]) {
        let playingMusic = nowPlaying.items.contains(where: \.state.isPlaying)
        let hasMusicWidget = model.showMusicWhenClosed && playingMusic
        let primaryActive = model.closedPrimaryWidgetActive(
            hasItems: !model.items.isEmpty,
            hasTimer: timer.isActive,
            hasMusic: hasMusicWidget
        )
        let includeActivities = primaryActive || model.closedActivitiesCanOpenPeek

        return model.balancedClosedWidgets(
            hasItems: !model.items.isEmpty,
            hasTimer: timer.isActive,
            hasMusic: hasMusicWidget,
            hasCalendar: activities.nextEventStart != nil,
            batteryPercent: activities.batteryPercent,
            isCharging: activities.isCharging,
            includeActivities: includeActivities
        )
    }

    private func currentClosedIslandWidth() -> CGFloat {
        let geometry = model.closedIslandGeometry
        let wings = balancedClosedWidgets()
        func wingContentWidth(_ widgets: [ClosedIslandWidget]) -> CGFloat {
            ShelfLayout.closedWingWidth(
                widgets: widgets,
                minimumWidth: geometry.wingWidth,
                itemCount: model.items.count,
                padding: geometry.outerInset,
                widgetSpacing: geometry.widgetSpacing,
                intelligenceActivity: model.intelligenceWingActivity,
                batteryShowsPercent: model.batteryShowPercentText
            )
        }
        let wingWidth = ShelfLayout.closedWingSlotWidth(
            left: wingContentWidth(wings.left),
            right: wingContentWidth(wings.right),
            catVisible: isIslandCatVisible
        )
        return ShelfLayout.closedCanvasWidth(
            compactWidth: model.compactSize.width,
            leftWingWidth: wingWidth,
            rightWingWidth: wingWidth
        )
    }

    private func topInset(on screen: NSScreen) -> CGFloat {
        let menuBarInset = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
        return max(max(menuBarInset, screen.safeAreaInsets.top), ShelfLayout.minimumTopInset)
    }

    private func compactSize(on screen: NSScreen) -> CGSize {
        let notchWidth: CGFloat?
        let notchHeight: CGFloat?

        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notchWidth = right.minX - left.maxX
            notchHeight = max(left.height, right.height)
        } else {
            notchWidth = nil
            notchHeight = nil
        }

        return ShelfLayout.compactSize(
            notchWidth: notchWidth,
            notchHeight: notchHeight,
            fallbackHeight: topInset(on: screen)
        )
    }

    private func updateScreenMetrics(on screen: NSScreen) {
        let inset = topInset(on: screen)
        if model.topInset != inset {
            model.topInset = inset
        }

        let compact = compactSize(on: screen)
        if model.compactSize != compact {
            model.compactSize = compact
        }
    }

    private func primaryScreen() -> NSScreen? {
        NSScreen.screens.first { $0.auxiliaryTopLeftArea != nil } ?? NSScreen.main ?? NSScreen.screens.first
    }

    private func preferredScreen() -> NSScreen? {
        switch model.multiMonitorBehavior {
        case .followCursor:
            return screen(containing: NSEvent.mouseLocation) ?? primaryScreen()
        case .primaryOnly:
            return primaryScreen()
        }
    }

    private func hoverScreen(containing point: NSPoint) -> NSScreen? {
        switch model.multiMonitorBehavior {
        case .followCursor:
            return screen(containing: point)
        case .primaryOnly:
            guard let primary = primaryScreen(), primary.frame.contains(point) else { return nil }
            return primary
        }
    }

    private func screen(containing point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }

    // MARK: - Panel presentation

    private func showPanel(on screen: NSScreen? = nil, keepAlive: TimeInterval? = nil) {
        guard !model.isPresentationActive else { return }

        guard let targetScreen = screen ?? activeScreen ?? preferredScreen() else {
            return
        }

        activeScreen = targetScreen
        updateScreenMetrics(on: targetScreen)
        // A pointer can re-enter while the close animation is still running.
        // Retire that transition before reversing the SwiftUI animation so
        // its delayed completion cannot order out the newly opened panel.
        isHiding = false
        let transitionID = transitionGate.begin()
        suppressReopen = false
        lastInsideDate = Date()
        keepAliveUntil = keepAlive.map { Date().addingTimeInterval($0) }

        let targetFrame = panelFrame(size: currentWindowSize(), on: targetScreen)

        if panel.isVisible {
            panel.ignoresMouseEvents = false
            if panel.frame != targetFrame {
                panel.setFrame(targetFrame, display: true)
            }
            if !model.isExpanded {
                withAnimation(Self.openAnimation) {
                    model.isExpanded = true
                }
            }
            return
        }

        model.isExpanded = false
        panel.alphaValue = 1
        panel.ignoresMouseEvents = false
        panel.setFrame(targetFrame, display: false)
        panel.orderFrontRegardless()

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(16))
            guard let self,
                self.transitionGate.isCurrent(transitionID),
                self.panel.isVisible,
                !self.isHiding
            else {
                return
            }

            withAnimation(Self.openAnimation) {
                self.model.isExpanded = true
            }
        }
    }

    private func hidePanel(animated: Bool = true, suppressReopen: Bool = false) {
        guard panel.isVisible, !isHiding else { return }

        self.suppressReopen = suppressReopen
        isHiding = true
        let closingTransitionID = transitionGate.begin()
        keepAliveUntil = nil
        panel.ignoresMouseEvents = true

        guard animated else {
            model.isExpanded = false
            isHiding = false
            // Re-sync rather than ordering out directly: an active
            // toast (or peek widget) keeps the collapsed panel up.
            syncCollapsedPeekVisibility()
            return
        }

        withAnimation(Self.closeAnimation) {
            model.isExpanded = false
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.closeDuration)
            guard let self,
                self.isHiding,
                self.transitionGate.isCurrent(closingTransitionID)
            else { return }
            self.isHiding = false
            // Same reasoning as the non-animated path: re-sync so a
            // toast that fired during the close animation keeps the
            // panel front instead of being ordered out with it.
            self.syncCollapsedPeekVisibility()
        }
    }

    /// Starts a timer from the header menu. The timer bar appears only after
    /// a duration is chosen, so no preset row slides into the island.
    private func startTimer(minutes: Int) {
        requestNotificationAuthorizationIfNeeded()
        timer.start(minutes: minutes)
        updatePanelSize(animated: false)
    }

    private func startPomodoro() {
        requestNotificationAuthorizationIfNeeded()
        timer.startPomodoro()
        updatePanelSize(animated: false)
    }

    private func requestNotificationAuthorizationIfNeeded() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }

    private func notifyUser(title: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.sound = .default

        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }

    /// Pastes the most recent clipboard-history text at the current cursor.
    ///
    /// The previous pasteboard content is restored a moment later (unless the
    /// user copied something else in between), so quick paste does not clobber
    /// whatever was on the clipboard before.
    private func quickPasteLatestText() {
        guard
            let text = clipboard.entries.first(where: { $0.kind == .text })?.text?
                .trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty
        else {
            model.showToast(model.strings.quickPasteNoText, symbol: "doc.on.clipboard")
            return
        }

        guard
            AXIsProcessTrustedWithOptions(
                NSDictionary(object: true, forKey: "AXTrustedCheckOptionPrompt" as NSString)
            )
        else {
            model.showToast(model.strings.quickPasteNeedsAccessibility, symbol: "lock.shield.fill")
            return
        }

        let pasteboard = NSPasteboard.general
        let previousItems = Self.savedPasteboardItems(from: pasteboard)

        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            model.showToast(model.strings.clipboardWriteFailed, symbol: "exclamationmark.triangle.fill")
            return
        }

        let pastedChangeCount = pasteboard.changeCount
        clipboard.markCurrentPasteboardAsSeen()
        postCommandV()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self, pasteboard.changeCount == pastedChangeCount else { return }
            Self.restorePasteboardItems(previousItems, to: pasteboard)
            clipboard.markCurrentPasteboardAsSeen()
        }
    }

    private func postCommandV() {
        guard let source = CGEventSource(stateID: .combinedSessionState) else { return }

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
        keyDown?.flags = .maskCommand
        keyDown?.post(tap: .cgSessionEventTap)

        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
        keyUp?.flags = .maskCommand
        keyUp?.post(tap: .cgSessionEventTap)
    }

    private struct SavedPasteboardItem {
        let dataByType: [(NSPasteboard.PasteboardType, Data)]
    }

    private static func savedPasteboardItems(from pasteboard: NSPasteboard) -> [SavedPasteboardItem] {
        (pasteboard.pasteboardItems ?? []).map { item in
            SavedPasteboardItem(
                dataByType: item.types.compactMap { type in
                    item.data(forType: type).map { (type, $0) }
                }
            )
        }
    }

    private static func restorePasteboardItems(_ items: [SavedPasteboardItem], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        for saved in items where !saved.dataByType.isEmpty {
            let item = NSPasteboardItem()
            for (type, data) in saved.dataByType {
                item.setData(data, forType: type)
            }
            pasteboard.writeObjects([item])
        }
    }

    /// Refreshes the presentation state at a low frequency. Mirroring
    /// detection is cheap but still throttled; explicit triggers
    /// (screen-parameter changes, pref/menu changes) force a re-check.
    /// Entering presentation mode collapses and orders the panel out and
    /// clears any keep-alive, so hover/timer popups stay suppressed;
    /// leaving it restores the collapsed peek when widgets exist.
    private func refreshPresentationState(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastPresentationCheck) > 0.8 else { return }
        lastPresentationCheck = Date()

        let autoDetected =
            model.hideDuringPresentation && PresentationDetector.isDisplayMirroringActive()
        let next: Bool =
            switch presentationOverride {
            case .forceOn: true
            case .forceOff: false
            case .none: autoDetected
            }

        guard next != model.isPresentationActive else { return }
        model.setPresentationActive(next)

        if next {
            keepAliveUntil = nil
            if panel.isVisible {
                hidePanel(animated: false, suppressReopen: true)
            }
            panel.orderOut(nil)
        } else {
            syncCollapsedPeekVisibility()
        }
    }

    /// Refreshes the cached full-screen state at a low frequency. Window-list
    /// lookups are too expensive for the 50 ms mouse polling timer.
    private func refreshFullScreenState(force: Bool = false) {
        guard model.hideWhenFullScreen else {
            if isFullScreenActive {
                isFullScreenActive = false
                syncCollapsedPeekVisibility()
            }
            return
        }

        guard force || Date().timeIntervalSince(lastFullScreenCheck) > 0.5 else { return }
        lastFullScreenCheck = Date()

        guard let screen = activeScreen ?? preferredScreen() else { return }
        let nextValue = FullScreenDetector.isFullScreen(on: screen)
        guard nextValue != isFullScreenActive else { return }

        isFullScreenActive = nextValue
        syncCollapsedPeekVisibility()
    }

    /// Toggles the clipboard history bar and resizes the panel in the same turn.
    ///
    /// Same pattern as `toggleMediaBar`/`resetTimer`: the stored flag is
    /// already updated here, so `currentWindowSize()` sees the new height
    /// and the window resize lands in the same frame as the SwiftUI layout.
    /// Resizing later (e.g. via a deferred publisher) would insert the bar
    /// into the old, shorter window for a frame and make it slide/clip.
    private func selectTab(_ tab: ShelfTab) {
        model.selectTab(tab)
        updatePanelSize(animated: false)
    }

    private func toggleMediaBar() {
        model.isMediaBarVisible.toggle()
        updatePanelSize(animated: false)
    }

    /// Deletes the timer and resizes the panel in the same turn.
    ///
    /// Deleting can drop `hasTimer` (bar flag off + timer was the only
    /// reason it was shown), and no publisher watches that transition:
    /// `$remainingSeconds` only syncs peek visibility. Without this
    /// synchronous resize the window stayed one bar taller than the
    /// SwiftUI content, leaving a gap at the top when the popup shrank
    /// back to the notch. The stored `remainingSeconds` is already
    /// updated here, so `currentWindowSize()` sees the new height.
    private func resetTimer() {
        timer.reset()
        updatePanelSize(animated: false)
    }

    /// Defers a panel resize to the next main-runloop turn.
    ///
    /// `@Published` emits before the new value is stored, so reading
    /// the model synchronously inside a sink resizes to the *previous*
    /// height — during a chat-height drag that kept the window one
    /// step behind the content (visible trembling), when the drop
    /// area reopened on a drop it left the window short while the
    /// content expanded (broken animation), and when an item was
    /// added/removed it kept the old item count entirely (the grown
    /// island clipped at the window's bottom edge). One turn later
    /// the property holds the new value and the resize lands together
    /// with the SwiftUI layout, before the next frame displays.
    /// `afterResize` runs right after, still in that same turn, for
    /// follow-ups that also read the just-changed model state.
    private func resizePanelSoon(
        animated: Bool, afterResize: @escaping @MainActor () -> Void = {}
    ) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.updatePanelSize(animated: animated)
                afterResize()
            }
        }
    }

    private func updatePanelSize(animated: Bool) {
        let screen = activeScreen ?? panel.screen ?? preferredScreen()
        guard let screen else { return }

        activeScreen = screen
        updateScreenMetrics(on: screen)

        let targetFrame = panelFrame(size: currentWindowSize(), on: screen)

        guard panel.frame != targetFrame else { return }

        if animated, panel.isVisible {
            // Animate the window in-step with the SwiftUI height animation
            // (`.easeInOut(0.22)` on `bubbleHeight` in ShelfView). Resizing
            // instantly while the content eased/springed to its new height
            // is what made the island jump when an item was deleted.
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(targetFrame, display: true)
            }
        } else {
            panel.setFrame(targetFrame, display: panel.isVisible)
        }
    }

    private func handleScreenChange() {
        if let screen = panel.screen ?? activeScreen {
            activeScreen = screen
        }
        updatePanelSize(animated: false)
        refreshPresentationState(force: true)
    }

    /// Positions the island flush with the top edge of the screen.
    private func panelFrame(size: CGSize, on screen: NSScreen) -> NSRect {
        ShelfLayout.panelFrame(size: size, screenFrame: screen.frame)
    }

    // MARK: - Quick Look & Share

    func presentQuickLook(for items: [ShelfItem]) {
        let urls = items.map(\.url)
        guard !urls.isEmpty else { return }

        quickLookURLs = urls
        extendKeepAlive(for: 2.0)

        guard let qlPanel = QLPreviewPanel.shared() else { return }
        if qlPanel.isVisible {
            qlPanel.reloadData()
        } else {
            qlPanel.dataSource = self
            qlPanel.delegate = self
            NSApp.activate(ignoringOtherApps: true)
            qlPanel.makeKeyAndOrderFront(nil)
        }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        quickLookURLs.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        quickLookURLs[index] as NSURL
    }

    private func presentSharePicker(for urls: [URL]) {
        guard !urls.isEmpty, let view = panel.contentView else { return }
        extendKeepAlive(for: 3.0)
        let picker = NSSharingServicePicker(items: urls)
        let anchor = NSRect(x: view.bounds.midX - 1, y: view.bounds.midY, width: 2, height: 2)
        picker.show(relativeTo: anchor, of: view, preferredEdge: .minY)
    }

    // MARK: - Status item

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isMenuClick =
            event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp
                && event?.modifierFlags.contains(.control) == true)

        if isMenuClick {
            presentStatusMenu()
        } else {
            togglePanel()
        }
    }

    private func togglePanel() {
        if panel.isVisible && model.isExpanded {
            hidePanel(suppressReopen: true)
        } else {
            showPanel(on: preferredScreen(), keepAlive: 4)
        }
    }

    private func presentStatusMenu() {
        guard let item = statusItem, let button = item.button else { return }

        item.menu = buildStatusMenu()
        button.performClick(nil)
        item.menu = nil
    }

    private func presentSettings() {
        NSApp.activate(ignoringOtherApps: true)

        if let settingsWindow {
            settingsWindow.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = SettingsView(
            model: model,
            clipboard: clipboard,
            onClearClipboardHistory: { [weak self] in
                self?.clearClipboardHistory()
            },
            onCheckForUpdates: { [weak self] in
                self?.checkForUpdate(manual: true)
            },
            onShowHelp: { [weak self] in
                self?.presentHelp()
            },
            onShowOnboarding: { [weak self] in
                self?.presentOnboarding()
            }
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = model.strings.settingsTitle
        window.contentView = NSHostingView(rootView: rootView)
        window.isReleasedWhenClosed = false
        window.center()
        settingsWindow = window
        window.makeKeyAndOrderFront(nil)
    }

    /// First-launch welcome flow (also replayable from Settings → About).
    /// Finishing or skipping marks onboarding complete; closing the window
    /// without finishing leaves it incomplete, so it shows again next launch.
    private func presentOnboarding() {
        NSApp.activate(ignoringOtherApps: true)

        if let onboardingWindow {
            onboardingWindow.makeKeyAndOrderFront(nil)
            return
        }

        let rootView = OnboardingView(model: model) { [weak self] in
            guard let self else { return }
            self.model.completeOnboarding()
            self.onboardingWindow?.close()
            self.onboardingWindow = nil
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 520),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = model.strings.onboardingWindowTitle
        window.contentView = NSHostingView(rootView: rootView)
        window.isReleasedWhenClosed = false
        window.center()
        onboardingWindow = window
        window.makeKeyAndOrderFront(nil)
    }

    private func clearClipboardHistory() {
        clipboard.clear()
        model.showToast(
            clipboard.entries.isEmpty ? model.strings.shelfCleared : model.strings.pinnedEntriesKept,
            symbol: clipboard.entries.isEmpty ? "clock.arrow.circlepath" : "pin.fill"
        )
    }

    private func checkForUpdate(manual: Bool) {
        UpdateChecker.check { [weak self] result in
            Task { @MainActor in
                guard let self else { return }

                switch result {
                case .available(let version, let url, let assetURL, let assetDigest):
                    self.handleAvailableUpdate(
                        version: version,
                        releaseURL: url,
                        assetURL: assetURL,
                        assetDigest: assetDigest,
                        manual: manual
                    )
                case .upToDate:
                    guard manual else { return }
                    NSApp.activate(ignoringOtherApps: true)
                    let alert = NSAlert()
                    alert.messageText = self.model.strings.updateNotAvailable
                    alert.addButton(withTitle: self.model.strings.ok)
                    alert.runModal()
                case .failed:
                    guard manual else { return }
                    NSApp.activate(ignoringOtherApps: true)
                    let alert = NSAlert()
                    alert.messageText = self.model.strings.updateCheckFailed
                    alert.addButton(withTitle: self.model.strings.ok)
                    alert.runModal()
                }
            }
        }
    }

    /// A newer release exists. Automatic checks install silently when
    /// the user opted in; otherwise they ask (unless this version was
    /// already declined), with the auto-update opt-in ticked the
    /// first time. Approving with the box ticked turns automatic
    /// updates on for future periodic checks.
    private func handleAvailableUpdate(
        version: String,
        releaseURL: URL,
        assetURL: URL?,
        assetDigest: String?,
        manual: Bool
    ) {
        let normalized = UpdateChecker.normalized(version)

        if !manual, model.autoUpdateEnabled {
            performUpdate(
                assetURL: assetURL,
                assetDigest: assetDigest,
                releaseURL: releaseURL,
                silent: true
            )
            return
        }

        if !manual, UpdateChecker.dismissedVersion == normalized {
            return
        }

        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = model.strings.updateAvailableTitle
        alert.informativeText = model.strings.updateAvailableBody(normalized)

        let checkbox = NSButton(
            checkboxWithTitle: model.strings.autoUpdateCheckbox,
            target: nil,
            action: nil
        )
        checkbox.state = (model.autoUpdateEnabled || !UpdateChecker.promptedBefore) ? .on : .off
        alert.accessoryView = checkbox

        alert.addButton(withTitle: model.strings.updateNow)
        alert.addButton(withTitle: model.strings.updateLater)
        let response = alert.runModal()
        UpdateChecker.markPrompted()

        if response == .alertFirstButtonReturn {
            model.setAutoUpdateEnabled(checkbox.state == .on)
            performUpdate(
                assetURL: assetURL,
                assetDigest: assetDigest,
                releaseURL: releaseURL,
                silent: false
            )
        } else {
            UpdateChecker.dismiss(normalized)
        }
    }

    /// Downloads and installs the update in place; on success the
    /// app terminates and the installer's helper relaunches it.
    /// Older releases without a DMG asset fall back to the browser.
    private func performUpdate(
        assetURL: URL?,
        assetDigest: String?,
        releaseURL: URL,
        silent: Bool
    ) {
        guard !isInstallingUpdate else { return }
        guard let assetURL else {
            if !silent {
                NSWorkspace.shared.open(releaseURL)
            }
            return
        }
        isInstallingUpdate = true
        model.showToast(model.strings.updatingTitle, symbol: "arrow.down.circle.fill")

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await AppUpdater.install(assetURL: assetURL, expectedDigest: assetDigest)
                // Bundle swapped; exit so the relauncher can open
                // the new version instead of reactivating this one.
                NSApp.terminate(nil)
            } catch {
                self.isInstallingUpdate = false
                if silent {
                    self.model.showToast(
                        self.model.strings.updateInstallFailed,
                        symbol: "exclamationmark.triangle.fill"
                    )
                } else {
                    NSApp.activate(ignoringOtherApps: true)
                    let alert = NSAlert()
                    alert.messageText = self.model.strings.updateInstallFailed
                    alert.addButton(withTitle: self.model.strings.openReleasePage)
                    alert.addButton(withTitle: self.model.strings.ok)
                    if alert.runModal() == .alertFirstButtonReturn {
                        NSWorkspace.shared.open(releaseURL)
                    }
                }
            }
        }
    }

    private func buildStatusMenu() -> NSMenu {
        let strings = model.strings
        let menu = NSMenu()
        menu.autoenablesItems = false

        let toggleItem = NSMenuItem(
            title: (panel.isVisible && model.isExpanded) ? strings.closeShelf : strings.openShelf,
            action: #selector(toggleFromStatusMenu),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        menu.addItem(
            menuItem(
                title: strings.addFiles,
                action: #selector(addFilesFromStatusMenu)
            )
        )

        menu.addItem(.separator())

        let clipboardItem = menuItem(
            title: strings.clipboardHistoryMenuTitle,
            action: #selector(toggleClipboardHistoryFromMenu)
        )
        clipboardItem.state = model.isClipboardHistoryVisible ? .on : .off
        menu.addItem(clipboardItem)

        let presentationItem = menuItem(
            title: strings.presentationModeMenuTitle,
            action: #selector(togglePresentationFromMenu)
        )
        presentationItem.state = model.isPresentationActive ? .on : .off
        menu.addItem(presentationItem)

        menu.addItem(
            menuItem(
                title: strings.settingsMenuItem,
                action: #selector(showSettingsFromStatusMenu),
                keyEquivalent: ","
            )
        )

        menu.addItem(.separator())

        let quitItem = menuItem(
            title: strings.quit,
            action: #selector(quitFromStatusMenu),
            keyEquivalent: "q"
        )
        menu.addItem(quitItem)

        return menu
    }
    private func menuItem(title: String, action: Selector, keyEquivalent: String = "") -> NSMenuItem {
        let item = NSMenuItem(
            title: title,
            action: action,
            keyEquivalent: keyEquivalent
        )
        item.target = self
        return item
    }

    @objc private func toggleFromStatusMenu() {
        togglePanel()
    }

    /// Cycles the manual override: off → force on (or force off when the
    /// detector already has presentation active) → back to automatic.
    @objc private func togglePresentationFromMenu() {
        switch presentationOverride {
        case .none:
            presentationOverride = model.isPresentationActive ? .forceOff : .forceOn
        case .forceOn, .forceOff:
            presentationOverride = .none
        }
        refreshPresentationState(force: true)
    }

    @objc private func toggleClipboardHistoryFromMenu() {
        selectTab(model.activeTab == .clipboard ? .files : .clipboard)
        if model.isClipboardHistoryVisible {
            showPanel(on: preferredScreen(), keepAlive: 4)
        }
    }

    @objc private func showSettingsFromStatusMenu() {
        presentSettings()
    }
    @objc private func quitFromStatusMenu() {
        NSApp.terminate(nil)
    }

    // MARK: - Add files

    @objc private func addFilesFromStatusMenu() {
        presentOpenPanel()
    }

    private func presentOpenPanel() {
        let wasVisible = panel.isVisible && model.isExpanded
        hidePanel(animated: false)

        NSApp.activate()

        let openPanel = NSOpenPanel()
        openPanel.title = model.strings.addFilesPanelTitle
        openPanel.prompt = model.strings.addFilesPanelPrompt
        openPanel.message = model.strings.addFilesPanelMessage
        openPanel.canChooseFiles = true
        openPanel.canChooseDirectories = true
        openPanel.allowsMultipleSelection = true
        openPanel.canCreateDirectories = false
        openPanel.resolvesAliases = true

        let response = openPanel.runModal()

        guard response == .OK, !openPanel.urls.isEmpty else {
            if wasVisible {
                showPanel(on: preferredScreen(), keepAlive: 2)
            }
            return
        }

        model.add(urls: openPanel.urls)
        showPanel(on: preferredScreen(), keepAlive: 4)
    }

    // MARK: - Help

    private func presentHelp() {
        hidePanel(animated: false)
        NSApp.activate()

        let alert = NSAlert()
        alert.messageText = model.strings.helpTitle
        alert.informativeText = model.strings.helpBody
        alert.addButton(withTitle: model.strings.ok)
        alert.runModal()
    }
}
