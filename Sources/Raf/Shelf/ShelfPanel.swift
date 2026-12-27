import AppKit
import SwiftUI

/// The floating translucent panel that hosts the shelf UI.
final class ShelfPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        appearance = NSAppearance(named: .darkAqua)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        isMovableByWindowBackground = false
        acceptsMouseMovedEvents = true
        ignoresMouseEvents = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// An `NSHostingView` that forwards the very first click to SwiftUI controls
/// even when the panel is not the key window.
///
/// It is also the island's drag destination. Plain shelf drops are
/// handled here (via `onPlainDrop`) instead of SwiftUI's `onDrop`:
/// SwiftUI installs its own `_PlatformDraggingDestinationView` in
/// front of the hosting view for `onDrop`, which swallowed every
/// drag event before this subclass (and therefore the drop ring's
/// dwell tracking) could ever see it. The chat's own nested `onDrop`
/// still works untouched — drops over the chat area resolve to its
/// deeper destination view, everything else lands here.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    var dropRingController: DropRingController?

    /// Handles a drop the ring did not consume: files go to the
    /// shelf, images/text become dropped-image/text items. Wired by
    /// `ShelfController`, which owns the model.
    var onPlainDrop: ((NSDraggingInfo) -> Bool)?

    /// Mirrors drag targeting into `model.isDropTargeted` for the
    /// island's drop highlight.
    var onDropTargetedChanged: ((Bool) -> Void)?

    private func screenPoint(_ info: NSDraggingInfo) -> NSPoint {
        guard let window else { return NSEvent.mouseLocation }
        return window.convertPoint(toScreen: info.draggingLocation)
    }

    /// Content a plain drop here can shelf (file, image or text).
    private func canHandlePlainDrop(_ info: NSDraggingInfo) -> Bool {
        let types = info.draggingPasteboard.types ?? []
        return types.contains(.fileURL)
            || types.contains(.png)
            || types.contains(.tiff)
            || types.contains(.string)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let controller = dropRingController else { return super.draggingEntered(sender) }
        let point = screenPoint(sender)
        let tracked = MainActor.assumeIsolated {
            controller.entered(info: sender, screenPoint: point)
        }
        if tracked || canHandlePlainDrop(sender) {
            onDropTargetedChanged?(true)
            return .copy
        }
        return super.draggingEntered(sender)
    }

    // `draggingLocation` is in the destination window's base coordinates;
    // the ring uses global screen coordinates so it can open at the cursor.
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let controller = dropRingController else { return super.draggingUpdated(sender) }
        let point = screenPoint(sender)
        let tracked = MainActor.assumeIsolated {
            // The island may switch to Files a moment after the drag
            // entered, so a drag refused then is offered again.
            controller.moved(screenPoint: point)
                || controller.entered(info: sender, screenPoint: point)
        }
        return tracked || canHandlePlainDrop(sender) ? .copy : []
    }

    override func wantsPeriodicDraggingUpdates() -> Bool {
        true
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        if let controller = dropRingController {
            MainActor.assumeIsolated { controller.exited() }
        }
        onDropTargetedChanged?(false)
        super.draggingExited(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDropTargetedChanged?(false)
        if let controller = dropRingController {
            let point = screenPoint(sender)
            let outcome = MainActor.assumeIsolated {
                controller.handlePerform(screenPoint: point)
            }
            if outcome == .consumed { return true }
        }
        if let onPlainDrop, onPlainDrop(sender) { return true }
        return super.performDragOperation(sender)
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        onDropTargetedChanged?(false)
        super.concludeDragOperation(sender)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}
