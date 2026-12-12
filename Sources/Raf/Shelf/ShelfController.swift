import AppKit
import Combine
import Quartz
import QuartzCore
import SwiftUI

/// Owns the floating island panel, the status bar item, and the hover monitor.
@MainActor
final class ShelfController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private static let openAnimation = Animation.spring(response: 0.26, dampingFraction: 0.72)
    // Critically damped so the island settles at the notch size instead of
    // disappearing while still slightly too wide.
    private static let closeAnimation = Animation.spring(response: 0.18, dampingFraction: 1)
    private static let closeDuration = Duration.milliseconds(240)
    private static let addedItemKeepAlive: TimeInterval = 1.0

    private let model = ShelfModel()
    private let nowPlaying = NowPlayingController()
    private let timer = ShelfTimerController()
    private let clipboard = ClipboardHistoryController()
    private let panel = ShelfPanel()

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
    private var presentationID = UUID()
    private var isHiding = false
    private var suppressReopen = false
    private var isTrackingMenu = false
    private var isStarted = false
    private var isFullScreenActive = false
    private var lastFullScreenCheck = Date.distantPast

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
            self.showPanel(on: self.preferredScreen(), keepAlive: 4)
        }

        configurePanel()
        configureStatusItem()
        configureHotkey()
        configureKeyMonitor()
        observeModel()
        observeScreens()
        observeMenus()
        nowPlaying.start()
        clipboard.start()
        startPolling()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil

        cancellables.removeAll()
        nowPlaying.stop()
        clipboard.stop()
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

        presentationID = UUID()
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
                onToggleClipboardHistory: { [weak self] in
                    self?.toggleClipboardHistory()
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
        let manager = GlobalHotkeyManager { [weak self] in
            self?.togglePanel()
        }
        manager.setEnabled(model.globalHotkeyEnabled)
        hotkeyManager = manager
    }

    private func configureKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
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

        model.$selectedIDs
            .dropFirst()
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updatePanelSize(animated: true)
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
    }

    private func handleItemsChange(_ items: [ShelfItem]) {
        let currentIDs = Set(items.map(\.id))
        let hasNewItems = !currentIDs.subtracting(previousItemIDs).isEmpty
        previousItemIDs = currentIDs

        if hasNewItems {
            extendKeepAlive(for: Self.addedItemKeepAlive)
        }

        updatePanelSize(animated: true)
        syncCollapsedPeekVisibility()
    }

    private var hasPlayingMedia: Bool {
        model.showMusicWhenClosed && nowPlaying.items.contains(where: \.state.isPlaying)
    }

    private var shouldPeekWhenCollapsed: Bool {
        !model.items.isEmpty || timer.isActive || hasPlayingMedia
    }

    private var shouldShowCollapsedPeek: Bool {
        shouldPeekWhenCollapsed && !(model.hideWhenFullScreen && isFullScreenActive)
    }

    private func syncCollapsedPeekVisibility() {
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
    }

    // MARK: - Hover behavior

    private func pollMouse() {
        guard isStarted, !isHiding else { return }

        refreshFullScreenState()

        let mouseLocation = NSEvent.mouseLocation
        guard let screen = hoverScreen(containing: mouseLocation) else { return }

        let isMouseButtonDown = (NSEvent.pressedMouseButtons & 1) != 0
        let isInHotZone = hotZone(on: screen, expandedForDrag: isMouseButtonDown).contains(mouseLocation)

        if !isInHotZone {
            suppressReopen = false
        }

        guard panel.isVisible && model.isExpanded else {
            guard !suppressReopen, isInHotZone else { return }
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

    /// The notch, or an expanded top-center target while dragging a file.
    private func hotZone(on screen: NSScreen, expandedForDrag: Bool) -> NSRect {
        let size = compactSize(on: screen)
        let width = expandedForDrag ? ShelfLayout.expandedWidth : size.width
        let height = expandedForDrag ? max(size.height + 24, 56) : size.height

        return NSRect(
            x: screen.frame.midX - (width / 2),
            y: screen.frame.maxY - height,
            width: width,
            height: height
        )
    }

    /// The fully expanded island rectangle.
    private func currentBubbleRect() -> NSRect {
        guard let screen = activeScreen else { return .zero }

        let size = currentWindowSize()

        return NSRect(
            x: screen.frame.midX - (size.width / 2),
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    private func currentWindowSize() -> CGSize {
        ShelfLayout.windowSize(
            forItemCount: model.items.count,
            topInset: model.topInset,
            mediaCount: model.isMediaBarVisible ? nowPlaying.items.count : 0,
            hasTimer: timer.isActive,
            hasSelection: model.hasMultipleSelection,
            hasClipboard: model.isClipboardHistoryVisible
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
        guard !isHiding else { return }

        guard let targetScreen = screen ?? activeScreen ?? preferredScreen() else {
            return
        }

        activeScreen = targetScreen
        updateScreenMetrics(on: targetScreen)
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

        presentationID = UUID()
        model.isExpanded = false
        panel.alphaValue = 1
        panel.ignoresMouseEvents = false
        panel.setFrame(targetFrame, display: false)
        panel.orderFrontRegardless()

        let identifier = presentationID
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(16))
            guard let self,
                self.presentationID == identifier,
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
        presentationID = UUID()
        keepAliveUntil = nil
        panel.ignoresMouseEvents = true

        guard animated else {
            model.isExpanded = false
            if !shouldShowCollapsedPeek {
                panel.orderOut(nil)
            }
            isHiding = false
            return
        }

        withAnimation(Self.closeAnimation) {
            model.isExpanded = false
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.closeDuration)
            guard let self, self.isHiding else { return }
            if !self.shouldShowCollapsedPeek {
                self.panel.orderOut(nil)
            }
            self.isHiding = false
        }
    }

    /// Starts a timer from the header menu. The timer bar appears only after
    /// a duration is chosen, so no preset row slides into the island.
    private func startTimer(minutes: Int) {
        timer.start(minutes: minutes)
        updatePanelSize(animated: false)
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
    private func toggleClipboardHistory() {
        model.isClipboardHistoryVisible.toggle()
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

    private func updatePanelSize(animated: Bool) {
        let screen = activeScreen ?? panel.screen ?? preferredScreen()
        guard let screen else { return }

        activeScreen = screen
        updateScreenMetrics(on: screen)

        let targetFrame = panelFrame(size: currentWindowSize(), on: screen)

        guard panel.frame != targetFrame else { return }

        panel.setFrame(targetFrame, display: panel.isVisible)
    }

    private func handleScreenChange() {
        if let screen = panel.screen ?? activeScreen {
            activeScreen = screen
        }
        updatePanelSize(animated: false)
    }

    /// Positions the island flush with the top edge of the screen.
    private func panelFrame(size: CGSize, on screen: NSScreen) -> NSRect {
        let x = (screen.frame.midX - (size.width / 2)).rounded(.down)
        let y = (screen.frame.maxY - size.height).rounded(.down)

        return NSRect(x: x, y: y, width: size.width, height: size.height)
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

        let copyItem = menuItem(
            title: strings.copyAll,
            action: #selector(copyAllFromStatusMenu)
        )
        copyItem.isEnabled = !model.items.isEmpty
        menu.addItem(copyItem)

        let clearItem = menuItem(
            title: strings.clearShelf,
            action: #selector(clearFromStatusMenu)
        )
        clearItem.isEnabled = !model.items.isEmpty
        menu.addItem(clearItem)

        let clipboardItem = menuItem(
            title: strings.clipboardHistoryMenuTitle,
            action: #selector(toggleClipboardHistoryFromMenu)
        )
        clipboardItem.state = model.isClipboardHistoryVisible ? .on : .off
        menu.addItem(clipboardItem)

        let clearClipboardItem = menuItem(
            title: strings.clearClipboardHistoryMenuTitle,
            action: #selector(clearClipboardHistoryFromMenu)
        )
        clearClipboardItem.isEnabled = !clipboard.entries.isEmpty
        menu.addItem(clearClipboardItem)

        menu.addItem(.separator())

        // Appearance submenu
        let appearanceItem = NSMenuItem(title: strings.appearanceMenuTitle, action: nil, keyEquivalent: "")
        let appearanceMenu = NSMenu()
        appearanceMenu.autoenablesItems = false

        let pureBlackItem = menuItem(title: strings.pureBlack, action: #selector(selectPureBlack))
        pureBlackItem.state = model.appearance == .pureBlack ? .on : .off
        appearanceMenu.addItem(pureBlackItem)

        let glassItem = menuItem(title: strings.frostedGlass, action: #selector(selectFrostedGlass))
        glassItem.state = model.appearance == .frostedGlass ? .on : .off
        appearanceMenu.addItem(glassItem)

        if #available(macOS 26.0, *) {
            let liquidGlassItem = menuItem(title: strings.liquidGlass, action: #selector(selectLiquidGlass))
            liquidGlassItem.state = model.appearance == .liquidGlass ? .on : .off
            appearanceMenu.addItem(liquidGlassItem)
        }

        appearanceItem.submenu = appearanceMenu
        menu.addItem(appearanceItem)

        // Multi-monitor submenu
        let monitorItem = NSMenuItem(title: strings.multiMonitorMenuTitle, action: nil, keyEquivalent: "")
        let monitorMenu = NSMenu()
        monitorMenu.autoenablesItems = false

        let followItem = menuItem(title: strings.followCursorScreen, action: #selector(selectFollowCursor))
        followItem.state = model.multiMonitorBehavior == .followCursor ? .on : .off
        monitorMenu.addItem(followItem)

        let primaryItem = menuItem(title: strings.primaryScreenOnly, action: #selector(selectPrimaryOnly))
        primaryItem.state = model.multiMonitorBehavior == .primaryOnly ? .on : .off
        monitorMenu.addItem(primaryItem)

        monitorItem.submenu = monitorMenu
        menu.addItem(monitorItem)

        // Global hotkey & Launch at login
        let hotkeyItem = menuItem(title: strings.globalHotkeyMenuTitle, action: #selector(toggleGlobalHotkey))
        hotkeyItem.state = model.globalHotkeyEnabled ? .on : .off
        menu.addItem(hotkeyItem)

        let loginItem = menuItem(title: strings.launchAtLoginMenuTitle, action: #selector(toggleLaunchAtLogin))
        loginItem.state = model.launchAtLoginEnabled ? .on : .off
        menu.addItem(loginItem)

        let animateMusicItem = menuItem(
            title: strings.animateMusicMenuTitle,
            action: #selector(toggleAnimateMusicVisualizer)
        )
        animateMusicItem.state = model.animateMusicVisualizer ? .on : .off
        menu.addItem(animateMusicItem)

        let showMusicItem = menuItem(
            title: strings.showMusicWhenClosedMenuTitle,
            action: #selector(toggleShowMusicWhenClosed)
        )
        showMusicItem.state = model.showMusicWhenClosed ? .on : .off
        menu.addItem(showMusicItem)

        let fullScreenItem = menuItem(
            title: strings.hideWhenFullScreenMenuTitle,
            action: #selector(toggleHideWhenFullScreen)
        )
        fullScreenItem.state = model.hideWhenFullScreen ? .on : .off
        menu.addItem(fullScreenItem)

        // Language submenu
        let languageItem = NSMenuItem(
            title: strings.languageMenuTitle,
            action: nil,
            keyEquivalent: ""
        )
        let languageMenu = NSMenu()
        languageMenu.autoenablesItems = false

        for language in AppLanguage.allCases {
            let item = NSMenuItem(
                title: language.displayName,
                action: language == .english
                    ? #selector(selectEnglish)
                    : #selector(selectTurkish),
                keyEquivalent: ""
            )
            item.target = self
            item.state = model.language == language ? .on : .off
            languageMenu.addItem(item)
        }

        languageItem.submenu = languageMenu
        menu.addItem(languageItem)

        menu.addItem(
            menuItem(
                title: strings.howToUse,
                action: #selector(showHelpFromStatusMenu)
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

    @objc private func copyAllFromStatusMenu() {
        model.copy(model.items)
    }

    @objc private func clearFromStatusMenu() {
        model.clear()
    }

    @objc private func toggleShowMusicWhenClosed() {
        model.setShowMusicWhenClosed(!model.showMusicWhenClosed)
        updatePanelSize(animated: false)
        syncCollapsedPeekVisibility()
    }

    @objc private func toggleHideWhenFullScreen() {
        model.setHideWhenFullScreen(!model.hideWhenFullScreen)
        refreshFullScreenState(force: true)
        syncCollapsedPeekVisibility()
    }

    @objc private func toggleClipboardHistoryFromMenu() {
        toggleClipboardHistory()
        if model.isClipboardHistoryVisible {
            showPanel(on: preferredScreen(), keepAlive: 4)
        }
    }

    @objc private func clearClipboardHistoryFromMenu() {
        clipboard.clear()
        model.showToast(model.strings.shelfCleared, symbol: "clock.arrow.circlepath")
    }

    @objc private func selectPureBlack() {
        model.setAppearance(.pureBlack)
    }

    @objc private func selectFrostedGlass() {
        model.setAppearance(.frostedGlass)
    }

    @objc private func selectLiquidGlass() {
        model.setAppearance(.liquidGlass)
    }

    @objc private func selectFollowCursor() {
        model.setMultiMonitorBehavior(.followCursor)
        updatePanelSize(animated: false)
    }

    @objc private func selectPrimaryOnly() {
        model.setMultiMonitorBehavior(.primaryOnly)
        updatePanelSize(animated: false)
    }

    @objc private func toggleGlobalHotkey() {
        let next = !model.globalHotkeyEnabled
        model.setGlobalHotkeyEnabled(next)
        hotkeyManager?.setEnabled(next)
    }

    @objc private func toggleLaunchAtLogin() {
        model.setLaunchAtLoginEnabled(!model.launchAtLoginEnabled)
    }

    @objc private func toggleAnimateMusicVisualizer() {
        model.setAnimateMusicVisualizer(!model.animateMusicVisualizer)
    }

    @objc private func quitFromStatusMenu() {
        NSApp.terminate(nil)
    }

    @objc private func selectEnglish() {
        model.setLanguage(.english)
    }

    @objc private func selectTurkish() {
        model.setLanguage(.turkish)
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

    @objc private func showHelpFromStatusMenu() {
        hidePanel(animated: false)
        NSApp.activate()

        let alert = NSAlert()
        alert.messageText = model.strings.helpTitle
        alert.informativeText = model.strings.helpBody
        alert.addButton(withTitle: model.strings.ok)
        alert.runModal()
    }
}
