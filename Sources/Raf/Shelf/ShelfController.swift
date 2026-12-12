import AppKit
import Combine
import QuartzCore
import SwiftUI

/// Owns the floating island panel, the status bar item, and the hover monitor.
@MainActor
final class ShelfController: NSObject {
    private static let openAnimation = Animation.spring(response: 0.26, dampingFraction: 0.72)
    // Critically damped so the island settles at the notch size instead of
    // disappearing while still slightly too wide.
    private static let closeAnimation = Animation.spring(response: 0.18, dampingFraction: 1)
    private static let closeDuration = Duration.milliseconds(240)
    private static let addedItemKeepAlive: TimeInterval = 1.0

    private let model = ShelfModel()
    private let panel = ShelfPanel()

    private var statusItem: NSStatusItem?
    private var pollTimer: Timer?
    private var itemsCancellable: AnyCancellable?
    private var screenObserver: NSObjectProtocol?
    private var menuObservers: [NSObjectProtocol] = []

    private var activeScreen: NSScreen?
    private var lastInsideDate = Date.distantPast
    private var keepAliveUntil: Date?
    private var previousItemIDs: Set<String> = []
    private var presentationID = UUID()
    private var isHiding = false
    private var suppressReopen = false
    private var isTrackingMenu = false
    private var isStarted = false

    // MARK: - Lifecycle

    func start() {
        guard !isStarted else { return }
        isStarted = true

        configurePanel()
        configureStatusItem()
        observeModel()
        observeScreens()
        observeMenus()
        startPolling()
    }

    func stop() {
        pollTimer?.invalidate()
        pollTimer = nil

        itemsCancellable?.cancel()
        itemsCancellable = nil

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
        let screen = screenUnderMouse() ?? NSScreen.main ?? NSScreen.screens.first
        showPanel(on: screen, keepAlive: 5)
    }

    // MARK: - Setup

    private func configurePanel() {
        let hostingView = FirstMouseHostingView(
            rootView: ShelfView(
                model: model,
                onAddFiles: { [weak self] in
                    self?.presentOpenPanel()
                })
        )
        hostingView.sizingOptions = []

        panel.contentView = hostingView

        if let screen = NSScreen.main {
            activeScreen = screen
            updateScreenMetrics(on: screen)
            let size = ShelfLayout.windowSize(
                forItemCount: model.items.count,
                topInset: model.topInset
            )
            panel.setContentSize(size)

            let frame = panelFrame(
                forItemCount: model.items.count,
                topInset: model.topInset,
                on: screen
            )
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

    private func observeModel() {
        previousItemIDs = Set(model.items.map(\.id))

        itemsCancellable = model.$items
            .dropFirst()
            .sink { [weak self] items in
                Task { @MainActor in
                    self?.handleItemsChange(items)
                }
            }
    }

    private func handleItemsChange(_ items: [ShelfItem]) {
        let currentIDs = Set(items.map(\.id))
        let hasNewItems = !currentIDs.subtracting(previousItemIDs).isEmpty
        previousItemIDs = currentIDs

        if hasNewItems {
            extendKeepAlive(for: Self.addedItemKeepAlive)
        }

        updatePanelSize(animated: true)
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

        let mouseLocation = NSEvent.mouseLocation
        guard let screen = screen(containing: mouseLocation) else { return }

        let isInHotZone = hotZone(on: screen).contains(mouseLocation)

        if !isInHotZone {
            suppressReopen = false
        }

        guard panel.isVisible else {
            guard !suppressReopen, isInHotZone else { return }
            showPanel(on: screen)
            return
        }

        if isTrackingMenu {
            lastInsideDate = Date()
            return
        }

        let isInsideBubble = currentBubbleRect().insetBy(dx: -6, dy: -6).contains(mouseLocation)
        let isMouseButtonDown = NSEvent.pressedMouseButtons != 0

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

    /// The notch, or the compact island on displays without one.
    private func hotZone(on screen: NSScreen) -> NSRect {
        let size = compactSize(on: screen)

        return NSRect(
            x: screen.frame.midX - (size.width / 2),
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    /// The fully expanded island rectangle.
    private func currentBubbleRect() -> NSRect {
        guard let screen = activeScreen else { return .zero }

        let height = ShelfLayout.bubbleHeight(
            forItemCount: model.items.count,
            topInset: model.topInset
        )

        return NSRect(
            x: screen.frame.midX - (ShelfLayout.width / 2),
            y: screen.frame.maxY - height,
            width: ShelfLayout.width,
            height: height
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

    private func screen(containing point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }

    private func screenUnderMouse() -> NSScreen? {
        screen(containing: NSEvent.mouseLocation)
    }

    // MARK: - Panel presentation

    private func showPanel(on screen: NSScreen? = nil, keepAlive: TimeInterval? = nil) {
        guard !isHiding else { return }

        guard let targetScreen = screen ?? activeScreen ?? screenUnderMouse() ?? NSScreen.main else {
            return
        }

        activeScreen = targetScreen
        updateScreenMetrics(on: targetScreen)
        let inset = model.topInset
        suppressReopen = false
        lastInsideDate = Date()
        keepAliveUntil = keepAlive.map { Date().addingTimeInterval($0) }

        let targetFrame = panelFrame(
            forItemCount: model.items.count,
            topInset: inset,
            on: targetScreen
        )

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
            panel.orderOut(nil)
            isHiding = false
            return
        }

        withAnimation(Self.closeAnimation) {
            model.isExpanded = false
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.closeDuration)
            guard let self, self.isHiding else { return }
            self.panel.orderOut(nil)
            self.isHiding = false
        }
    }

    private func updatePanelSize(animated: Bool) {
        let screen = activeScreen ?? panel.screen ?? NSScreen.main
        guard let screen else { return }

        activeScreen = screen
        updateScreenMetrics(on: screen)

        let targetFrame = panelFrame(
            forItemCount: model.items.count,
            topInset: model.topInset,
            on: screen
        )

        guard panel.frame != targetFrame else { return }

        if panel.isVisible, animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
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
    }

    /// Positions the island flush with the top edge of the screen.
    private func panelFrame(
        forItemCount count: Int,
        topInset: CGFloat,
        on screen: NSScreen
    ) -> NSRect {
        let size = ShelfLayout.windowSize(forItemCount: count, topInset: topInset)
        let x = (screen.frame.midX - (size.width / 2)).rounded(.down)
        let y = (screen.frame.maxY - size.height).rounded(.down)

        return NSRect(x: x, y: y, width: size.width, height: size.height)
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
        if panel.isVisible {
            hidePanel(suppressReopen: true)
        } else {
            showPanel(on: screenUnderMouse() ?? NSScreen.main, keepAlive: 4)
        }
    }

    private func presentStatusMenu() {
        guard let item = statusItem, let button = item.button else { return }

        // Presenting through the status item itself lets AppKit position and
        // track the menu correctly at the top edge of the screen. The menu is
        // only assigned for this presentation so plain left-clicks keep
        // toggling the shelf instead of opening the menu.
        item.menu = buildStatusMenu()
        button.performClick(nil)
        item.menu = nil
    }

    private func buildStatusMenu() -> NSMenu {
        let strings = model.strings
        let menu = NSMenu()
        menu.autoenablesItems = false

        let toggleItem = NSMenuItem(
            title: panel.isVisible ? strings.closeShelf : strings.openShelf,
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

        menu.addItem(.separator())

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
        let wasVisible = panel.isVisible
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
                showPanel(on: screenUnderMouse() ?? NSScreen.main, keepAlive: 2)
            }
            return
        }

        model.add(urls: openPanel.urls)
        showPanel(on: screenUnderMouse() ?? NSScreen.main, keepAlive: 4)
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
