import AppKit
import Combine
import UniformTypeIdentifiers

/// The flipfile-style action ring: when a drag pauses over the island
/// for a short dwell instead of dropping right away, a ring of action
/// slices opens around the cursor. Pointing at a slice and letting go
/// runs that action on the dragged files (via `FileDropActions`, with
/// the results shelved); letting go in the middle (or never pausing)
/// keeps the plain shelf drop.
///
/// Drag events are observed on the island's hosting view (forwarded
/// here first, then to SwiftUI's own `onDrop`) and on the ring panel
/// itself, which becomes the drag destination while the cursor
/// travels out to a slice. A cursor poll drives the highlight in that
/// phase and cleans up if the drop lands elsewhere.
@MainActor
final class DropRingController {
    enum PerformOutcome {
        case consumed
        case fallThrough
        case notTracking
    }

    private static let size: CGFloat = 300
    private static let dwellDelay: Duration = .milliseconds(550)
    private static let dwellTolerance: CGFloat = 10
    private static let deadzoneRadius: CGFloat = 56
    private static let cancelRadius: CGFloat = 380
    private static let maxOpenDuration: TimeInterval = 30

    /// Mid-angle (AppKit coordinates, y up) of slice `index` when
    /// `count` slices are spread evenly, starting at the top.
    static func sliceMidAngle(index: Int, count: Int) -> Double {
        let step = 2 * Double.pi / Double(count)
        return Double.pi / 2 - (Double(index) + 0.5) * step
    }

    /// Half-width of one drawn slice. A slice never spans more than
    /// 60° (one sixth of the ring), so a lone action — e.g. ZIP for
    /// a folder — is a single 60° wedge at the top instead of the
    /// whole circumference.
    static func sliceHalfWidth(count: Int) -> Double {
        min(Double.pi / Double(count), Double.pi / 6)
    }

    private let model: ShelfModel
    private var cancellables: Set<AnyCancellable> = []

    private var panel: NSPanel?
    private var ringView: DropRingView?

    private var trackedURLs: [URL] = []
    private var actions: [DropRingAction] = []
    private var center: NSPoint = .zero
    private var anchor: NSPoint = .zero
    private var isTracking = false
    private(set) var isRingOpen = false
    private var selectedIndex: Int?
    private var dwellGeneration = 0
    private var pollTimer: Timer?
    private var openedAt: Date = .distantPast

    init(model: ShelfModel) {
        self.model = model

        model.$dropRingEnabled
            .sink { [weak self] enabled in
                MainActor.assumeIsolated {
                    if !enabled { self?.cancelAll() }
                }
            }
            .store(in: &cancellables)

        model.$isIntelligenceChatVisible
            .sink { [weak self] visible in
                MainActor.assumeIsolated {
                    if visible { self?.cancelAll() }
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - Drag observation (island hosting view)

    func fileURLs(in info: NSDraggingInfo) -> [URL] {
        let pasteboard = info.draggingPasteboard
        if let items = pasteboard.pasteboardItems {
            let urls = items.compactMap { item -> URL? in
                guard let path = item.string(forType: .fileURL) else { return nil }
                let url =
                    URL(string: path).flatMap { $0.isFileURL ? $0 : nil }
                    ?? URL(fileURLWithPath: path)
                return url.path.isEmpty ? nil : url
            }
            if !urls.isEmpty { return urls }
        }
        if let objects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) {
            return objects.compactMap { ($0 as? NSURL).map { $0 as URL } }
        }
        return []
    }

    private var isEligible: Bool {
        model.dropRingEnabled
            && !model.isIntelligenceChatVisible
            && !model.isPresentationActive
    }

    /// Returns true when the drag is worth tracking (the caller still
    /// forwards to SwiftUI so the shelf highlight works).
    func entered(info: NSDraggingInfo, screenPoint: NSPoint) -> Bool {
        guard isEligible else { return false }
        let urls = fileURLs(in: info)
        guard !urls.isEmpty else { return false }
        let sliceActions = FileDropActions.actions(for: urls)
        guard !sliceActions.isEmpty else { return false }

        if isTracking || isRingOpen, trackedURLs == urls {
            if isRingOpen { updateSelection(screenPoint) }
            return true
        }

        trackedURLs = urls
        actions = sliceActions
        anchor = screenPoint
        isTracking = true
        scheduleDwell()
        return true
    }

    @discardableResult
    func moved(screenPoint: NSPoint) -> Bool {
        if isRingOpen {
            updateSelection(screenPoint)
            return true
        }
        guard isTracking else { return false }
        if hypot(screenPoint.x - anchor.x, screenPoint.y - anchor.y) > Self.dwellTolerance {
            anchor = screenPoint
            scheduleDwell()
        }
        return true
    }

    func exited() {
        // While the ring is open the cursor legitimately leaves the
        // island bounds on its way to a slice; the poll governs then.
        guard !isRingOpen else { return }
        cancelTracking()
    }

    /// Drop landed on the island hosting view.
    func handlePerform(screenPoint: NSPoint) -> PerformOutcome {
        guard isTracking || isRingOpen, !trackedURLs.isEmpty else {
            return .notTracking
        }
        updateSelection(screenPoint)
        if isRingOpen, let index = selectedIndex, actions.indices.contains(index) {
            let action = actions[index]
            execute(action)
            return .consumed
        }
        cancelAll()
        return .fallThrough
    }

    // MARK: - Drag observation (ring panel)

    func ringEntered(screenPoint: NSPoint) -> Bool {
        guard isRingOpen else { return false }
        updateSelection(screenPoint)
        return true
    }

    func ringMoved(screenPoint: NSPoint) {
        guard isRingOpen else { return }
        updateSelection(screenPoint)
    }

    /// Drop landed on the ring panel itself. A picked slice runs its
    /// action; the deadzone behaves like a plain shelf drop.
    func handleRingPerform(screenPoint: NSPoint) -> Bool {
        guard isTracking || isRingOpen, !trackedURLs.isEmpty else { return false }
        updateSelection(screenPoint)
        if isRingOpen, let index = selectedIndex, actions.indices.contains(index) {
            execute(actions[index])
        } else {
            let urls = trackedURLs
            cancelAll()
            model.add(urls: urls)
        }
        return true
    }

    // MARK: - Dwell and ring lifecycle

    private func scheduleDwell() {
        dwellGeneration += 1
        let generation = dwellGeneration
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.dwellDelay)
            guard let self, self.dwellGeneration == generation,
                self.isTracking, !self.isRingOpen
            else { return }
            self.openRing(at: self.anchor)
        }
    }

    private func openRing(at point: NSPoint) {
        center = clampedCenter(point)
        ensurePanel()
        guard let panel, let ringView else { return }

        let titles = actions.map { model.strings.dropRingTitle($0) }
        let icon = trackedURLs.first.map {
            NSWorkspace.shared.icon(forFile: $0.path)
        }
        ringView.configure(
            actions: actions,
            titles: titles,
            fileIcon: icon,
            panelSize: Self.size,
            deadzoneRadius: Self.deadzoneRadius
        )
        selectedIndex = nil

        let frame = NSRect(
            x: center.x - Self.size / 2,
            y: center.y - Self.size / 2,
            width: Self.size,
            height: Self.size
        )
        panel.setFrame(frame, display: true)
        // Publish the hit-testable state before making the panel visible.
        // AppKit may deliver `draggingEntered` synchronously from the
        // order-front transition when the ring opens under the pointer.
        isRingOpen = true
        openedAt = Date()
        panel.orderFrontRegardless()
        updateSelection(NSEvent.mouseLocation)
        startPolling()
    }

    private func clampedCenter(_ point: NSPoint) -> NSPoint {
        let screen =
            NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) }
            ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return point }
        let half = Self.size / 2
        return NSPoint(
            x: min(max(point.x, visible.minX + half), visible.maxX - half),
            y: min(max(point.y, visible.minY + half), visible.maxY - half)
        )
    }

    private func ensurePanel() {
        guard panel == nil else { return }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.size, height: Self.size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = false
        panel.acceptsMouseMovedEvents = true
        panel.isReleasedWhenClosed = false
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]

        let view = DropRingView(frame: NSRect(x: 0, y: 0, width: Self.size, height: Self.size))
        view.controller = self
        view.registerForDraggedTypes([.fileURL])
        panel.contentView = view

        self.panel = panel
        self.ringView = view
    }

    private func updateSelection(_ screenPoint: NSPoint) {
        guard isRingOpen, !actions.isEmpty else { return }
        let dx = screenPoint.x - center.x
        let dy = screenPoint.y - center.y
        let distance = hypot(dx, dy)

        var index: Int?
        if distance >= Self.deadzoneRadius {
            // Selection follows the drawn wedges exactly: a slice
            // covers at most 60° around its mid-angle, so pointing
            // into the gap between slices (or anywhere but a lone
            // slice's wedge) selects nothing.
            let angle = atan2(Double(dy), Double(dx))
            let halfWidth = Self.sliceHalfWidth(count: actions.count)
            for candidate in actions.indices {
                var diff = abs(angle - Self.sliceMidAngle(index: candidate, count: actions.count))
                while diff > Double.pi { diff = 2 * Double.pi - diff }
                if diff <= halfWidth {
                    index = candidate
                    break
                }
            }
        }

        if index != selectedIndex {
            selectedIndex = index
            ringView?.selectedIndex = index
            ringView?.needsDisplay = true
        }
    }

    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollTick() }
        }
    }

    private func pollTick() {
        guard isRingOpen else {
            pollTimer?.invalidate()
            pollTimer = nil
            return
        }
        // Dropped (or cancelled) somewhere else: the button is up and
        // no perform reached us, so do not leave a stuck ring behind.
        if (NSEvent.pressedMouseButtons & 1) == 0
            || Date().timeIntervalSince(openedAt) > Self.maxOpenDuration
        {
            cancelAll()
            return
        }
        let location = NSEvent.mouseLocation
        if hypot(location.x - center.x, location.y - center.y) > Self.cancelRadius {
            cancelAll()
            return
        }
        updateSelection(location)
    }

    // MARK: - Execution

    private func execute(_ action: DropRingAction) {
        let urls = trackedURLs
        cancelAll()
        guard !urls.isEmpty else { return }

        model.showToast(model.strings.dropRingConverting, symbol: action.symbol)
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let outputs = try await FileDropActions.perform(action, urls: urls)
                if !outputs.isEmpty {
                    self.model.add(urls: outputs)
                }
                self.model.showToast(
                    self.model.strings.dropRingDone,
                    symbol: action.symbol
                )
            } catch {
                self.model.showToast(
                    self.model.strings.dropRingFailed,
                    symbol: "exclamationmark.triangle.fill"
                )
            }
        }
    }

    private func cancelTracking() {
        dwellGeneration += 1
        isTracking = false
        trackedURLs = []
        actions = []
        selectedIndex = nil
    }

    private func cancelAll() {
        cancelTracking()
        isRingOpen = false
        pollTimer?.invalidate()
        pollTimer = nil
        panel?.orderOut(nil)
    }
}

/// Draws the ring slices. Pure AppKit because the panel must be a
/// plain drag destination with no SwiftUI sizing interference.
final class DropRingView: NSView {
    weak var controller: DropRingController?

    var selectedIndex: Int? {
        didSet { needsDisplay = true }
    }

    private var actions: [DropRingAction] = []
    private var titles: [String] = []
    private var fileIcon: NSImage?
    private var panelSize: CGFloat = 300
    private var deadzoneRadius: CGFloat = 56

    func configure(
        actions: [DropRingAction],
        titles: [String],
        fileIcon: NSImage?,
        panelSize: CGFloat,
        deadzoneRadius: CGFloat
    ) {
        self.actions = actions
        self.titles = titles
        self.fileIcon = fileIcon
        self.panelSize = panelSize
        self.deadzoneRadius = deadzoneRadius
        selectedIndex = nil
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !actions.isEmpty else { return }
        let center = NSPoint(x: bounds.midX, y: bounds.midY)
        let outerRadius = panelSize / 2 - 6
        let innerRadius = deadzoneRadius + 6
        let count = actions.count

        // Base disc behind the slices. Dark enough that the white
        // icons stay legible over bright wallpapers/content.
        let base = NSBezierPath(
            ovalIn: NSRect(
                x: center.x - outerRadius, y: center.y - outerRadius,
                width: outerRadius * 2, height: outerRadius * 2
            ))
        NSColor.black.withAlphaComponent(0.74).setFill()
        base.fill()
        NSColor.white.withAlphaComponent(0.14).setStroke()
        base.lineWidth = 1
        base.stroke()

        let gap: Double = 0.03
        for index in actions.indices {
            let mid = DropRingController.sliceMidAngle(index: index, count: count)
            let isSelected = index == selectedIndex
            let wedge = wedgePath(
                center: center, inner: innerRadius, outer: outerRadius,
                mid: mid, half: DropRingController.sliceHalfWidth(count: count) - gap
            )
            if isSelected {
                NSColor(calibratedRed: 0.42, green: 0.52, blue: 1.0, alpha: 1.0).setFill()
            } else {
                NSColor.white.withAlphaComponent(0.24).setFill()
            }
            wedge.fill()
            NSColor.white.withAlphaComponent(isSelected ? 0.7 : 0.3).setStroke()
            wedge.lineWidth = 1
            wedge.stroke()

            let iconRadius = (innerRadius + outerRadius) / 2 + 14
            let iconPoint = NSPoint(
                x: center.x + CGFloat(cos(mid)) * iconRadius,
                y: center.y + CGFloat(sin(mid)) * iconRadius
            )
            if let symbol = tintedSymbol(
                actions[index].symbol,
                pointSize: 21,
                color: .white
            ) {
                NSGraphicsContext.saveGraphicsState()
                let shadow = NSShadow()
                shadow.shadowColor = NSColor.black.withAlphaComponent(0.55)
                shadow.shadowBlurRadius = 3
                shadow.shadowOffset = NSSize(width: 0, height: -1)
                shadow.set()
                symbol.draw(
                    at: NSPoint(x: iconPoint.x - symbol.size.width / 2, y: iconPoint.y - symbol.size.height / 2),
                    from: .zero,
                    operation: .sourceOver,
                    fraction: 1
                )
                NSGraphicsContext.restoreGraphicsState()
            }

        }

        // Slice labels are icon-only on the ring itself (titles
        // overflowed the wedges). The hovered slice's purpose is
        // spelled out in the center disc instead (see below).

        // Center disc showing what is being dragged.
        let disc = NSBezierPath(
            ovalIn: NSRect(
                x: center.x - deadzoneRadius, y: center.y - deadzoneRadius,
                width: deadzoneRadius * 2, height: deadzoneRadius * 2
            ))
        NSColor.black.withAlphaComponent(0.9).setFill()
        disc.fill()
        NSColor.white.withAlphaComponent(0.28).setStroke()
        disc.lineWidth = 1
        disc.stroke()

        let selectedTitle =
            selectedIndex.flatMap { titles.indices.contains($0) ? titles[$0] : nil }
        if let fileIcon {
            // With a slice hovered, the icon rides up and the
            // action's name sits under it in the disc.
            let iconSize: CGFloat = selectedTitle == nil ? 38 : 30
            let iconCenterY = selectedTitle == nil ? center.y : center.y + 15
            fileIcon.draw(
                in: NSRect(
                    x: center.x - iconSize / 2, y: iconCenterY - iconSize / 2,
                    width: iconSize, height: iconSize
                ),
                from: .zero,
                operation: .sourceOver,
                fraction: 1
            )
        }

        if let selectedTitle {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineBreakMode = .byTruncatingTail
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
                .foregroundColor: NSColor.white.withAlphaComponent(0.95),
                .paragraphStyle: style,
            ]
            let titleRect = NSRect(
                x: center.x - deadzoneRadius + 8,
                y: center.y - 36,
                width: (deadzoneRadius - 8) * 2,
                height: 17
            )
            (selectedTitle as NSString).draw(in: titleRect, withAttributes: attrs)
        }
    }

    private func wedgePath(
        center: NSPoint, inner: CGFloat, outer: CGFloat, mid: Double, half: Double
    ) -> NSBezierPath {
        let start = (mid + half) * 180 / Double.pi
        let end = (mid - half) * 180 / Double.pi
        let path = NSBezierPath()
        path.appendArc(
            withCenter: center, radius: outer, startAngle: CGFloat(start), endAngle: CGFloat(end), clockwise: true)
        let innerEnd = NSPoint(
            x: center.x + CGFloat(cos(mid - half)) * inner,
            y: center.y + CGFloat(sin(mid - half)) * inner
        )
        path.line(to: innerEnd)
        path.appendArc(
            withCenter: center, radius: inner, startAngle: CGFloat(end), endAngle: CGFloat(start), clockwise: false)
        path.close()
        return path
    }

    private func tintedSymbol(_ name: String, pointSize: CGFloat, color: NSColor) -> NSImage? {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        let configured =
            base.withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
            ) ?? base
        let size = configured.size
        let tinted = NSImage(size: size)
        tinted.lockFocus()
        configured.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
        color.setFill()
        NSRect(origin: .zero, size: size).fill(using: .sourceAtop)
        tinted.unlockFocus()
        return tinted
    }

    // MARK: - Drag destination (the ring panel itself)

    private func screenPoint(_ info: NSDraggingInfo) -> NSPoint {
        guard let window else { return NSEvent.mouseLocation }
        return window.convertPoint(toScreen: info.draggingLocation)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let controller else { return [] }
        return MainActor.assumeIsolated {
            controller.ringEntered(screenPoint: screenPoint(sender)) ? .copy : []
        }
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let controller else { return [] }
        let point = screenPoint(sender)
        return MainActor.assumeIsolated {
            controller.ringMoved(screenPoint: point)
            return controller.isRingOpen ? .copy : []
        }
    }

    override func wantsPeriodicDraggingUpdates() -> Bool {
        true
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        true
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let controller else { return false }
        let point = screenPoint(sender)
        return MainActor.assumeIsolated { controller.handleRingPerform(screenPoint: point) }
    }
}
