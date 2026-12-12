import CoreGraphics

/// Shared sizing rules for the shelf panel.
///
/// The SwiftUI hierarchy and the `NSWindow` must agree on the panel height,
/// so every measurement lives in one place.
enum ShelfLayout {
    static let width: CGFloat = 380
    static let topCornerRadius: CGFloat = 6
    static let bottomCornerRadius: CGFloat = 14
    static let minimumTopInset: CGFloat = 8

    static var expandedWidth: CGFloat {
        width + (topCornerRadius * 2)
    }

    /// Fallback size for displays without a physical notch.
    static let fallbackCompactWidth: CGFloat = 200
    static let minimumCompactHeight: CGFloat = 12

    static let headerHeight: CGFloat = 44
    static let mediaBarHeight: CGFloat = 48
    static let timerBarHeight: CGFloat = 38
    static let clipboardBarHeight: CGFloat = 92
    static let intelligenceChatHeight: CGFloat = 228
    static let selectionBarHeight: CGFloat = 34
    static let footerHeight: CGFloat = 40
    static let rowHeight: CGFloat = 44
    static let rowSpacing: CGFloat = 2
    static let listPadding: CGFloat = 8
    static let maximumListHeight: CGFloat = 320
    static let emptyListHeight: CGFloat = 152

    /// The height of the scrollable list area for a given number of items.
    static func listHeight(forItemCount count: Int) -> CGFloat {
        guard count > 0 else { return emptyListHeight }

        let rows = CGFloat(count) * rowHeight
        let spacing = CGFloat(max(count - 1, 0)) * rowSpacing
        let padded = rows + spacing + (listPadding * 2)
        return min(padded, maximumListHeight)
    }

    /// The full panel height, including the header, optional bars, footer, and dividers.
    static func panelHeight(
        forItemCount count: Int,
        mediaCount: Int = 0,
        hasTimer: Bool = false,
        hasSelection: Bool = false,
        hasClipboard: Bool = false,
        hasIntelligenceChat: Bool = false
    ) -> CGFloat {
        var height = headerHeight + 1 + listHeight(forItemCount: count) + 1 + footerHeight
        if mediaCount > 0 {
            height += CGFloat(mediaCount) * mediaBarHeight + 1
        }
        if hasTimer {
            height += timerBarHeight + 1
        }
        if hasClipboard {
            height += clipboardBarHeight + 1
        }
        if hasIntelligenceChat {
            height += intelligenceChatHeight + 1
        }
        if hasSelection {
            height += selectionBarHeight + 1
        }
        return height
    }

    /// The height of the black island, including the menu bar/notch inset.
    static func bubbleHeight(
        forItemCount count: Int,
        topInset: CGFloat,
        mediaCount: Int = 0,
        hasTimer: Bool = false,
        hasSelection: Bool = false,
        hasClipboard: Bool = false,
        hasIntelligenceChat: Bool = false
    ) -> CGFloat {
        topInset
            + panelHeight(
                forItemCount: count,
                mediaCount: mediaCount,
                hasTimer: hasTimer,
                hasSelection: hasSelection,
                hasClipboard: hasClipboard,
                hasIntelligenceChat: hasIntelligenceChat
            )
    }

    /// The window exactly matches the island; there is no shadow padding.
    static func windowSize(
        forItemCount count: Int,
        topInset: CGFloat,
        mediaCount: Int = 0,
        hasTimer: Bool = false,
        hasSelection: Bool = false,
        hasClipboard: Bool = false,
        hasIntelligenceChat: Bool = false,
        closedWidth: CGFloat = 0
    ) -> CGSize {
        CGSize(
            // A closed island with many widgets can be wider than the
            // expanded shelf; the window grows to fit it (centered).
            width: max(expandedWidth, closedWidth),
            height: bubbleHeight(
                forItemCount: count,
                topInset: topInset,
                mediaCount: mediaCount,
                hasTimer: hasTimer,
                hasSelection: hasSelection,
                hasClipboard: hasClipboard,
                hasIntelligenceChat: hasIntelligenceChat
            )
        )
    }

    /// Smallest horizontal inset a wing allows on each side. The wing can
    /// shrink down to content + spacing + 2×this floor, but never below,
    /// so content always keeps a sliver of breathing room.
    static let closedWingMinimumPadding: CGFloat = 4

    /// Width of one closed-island wing. `minimumWidth` is the user's wing
    /// width setting and acts as the target width: the wing is exactly
    /// that wide whenever it fits the content, and only grows past it
    /// (down to the floor padding) when the content needs more room.
    static func closedWingWidth(
        widgets: [ClosedIslandWidget],
        minimumWidth: CGFloat,
        itemCount: Int = 1,
        widgetSpacing: CGFloat = 8
    ) -> CGFloat {
        guard !widgets.isEmpty else { return 0 }

        let content = widgets.reduce(CGFloat(0)) { $0 + $1.contentWidth(itemCount: itemCount) }
        let spacing = CGFloat(max(0, widgets.count - 1)) * widgetSpacing
        return max(minimumWidth, content + spacing + closedWingMinimumPadding * 2)
    }

    /// Horizontal inset to actually use inside a wing. It is the user's
    /// preferred padding, shrunk as needed so the content fits the wing's
    /// target width — this is what lets the wing (and therefore the whole
    /// closed island) genuinely narrow when the user lowers the setting.
    static func closedWingEffectivePadding(
        widgets: [ClosedIslandWidget],
        targetWidth: CGFloat,
        itemCount: Int = 1,
        preferredPadding: CGFloat,
        widgetSpacing: CGFloat = 8
    ) -> CGFloat {
        guard !widgets.isEmpty else { return preferredPadding }

        let width = closedWingWidth(
            widgets: widgets,
            minimumWidth: targetWidth,
            itemCount: itemCount,
            widgetSpacing: widgetSpacing
        )
        let content = widgets.reduce(CGFloat(0)) { $0 + $1.contentWidth(itemCount: itemCount) }
        let spacing = CGFloat(max(0, widgets.count - 1)) * widgetSpacing
        let available = max(0, width - content - spacing)
        return min(preferredPadding, max(closedWingMinimumPadding, available / 2))
    }

    /// Total closed-island width for the given left/right widget lists.
    static func closedIslandWidth(
        compactWidth: CGFloat,
        leftWidgets: [ClosedIslandWidget],
        rightWidgets: [ClosedIslandWidget],
        minimumWingWidth: CGFloat,
        itemCount: Int = 1,
        widgetSpacing: CGFloat = 8
    ) -> CGFloat {
        compactWidth
            + closedWingWidth(
                widgets: leftWidgets,
                minimumWidth: minimumWingWidth,
                itemCount: itemCount,
                widgetSpacing: widgetSpacing
            )
            + closedWingWidth(
                widgets: rightWidgets,
                minimumWidth: minimumWingWidth,
                itemCount: itemCount,
                widgetSpacing: widgetSpacing
            )
    }

    /// The collapsed bar matches the physical notch when the display has one.
    static func compactSize(
        notchWidth: CGFloat?,
        notchHeight: CGFloat?,
        fallbackHeight: CGFloat
    ) -> CGSize {
        if let notchWidth, let notchHeight, notchWidth > 0, notchHeight > 0 {
            return CGSize(width: notchWidth, height: notchHeight)
        }

        return CGSize(
            width: fallbackCompactWidth,
            height: max(minimumCompactHeight, fallbackHeight)
        )
    }
}
