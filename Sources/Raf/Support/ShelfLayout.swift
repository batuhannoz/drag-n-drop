import CoreGraphics

/// Shared sizing rules for the shelf panel.
///
/// The SwiftUI hierarchy and the `NSWindow` must agree on the panel height,
/// so every measurement lives in one place.
enum ShelfLayout {
    static let width: CGFloat = 408
    static let topCornerRadius: CGFloat = 6
    static let bottomCornerRadius: CGFloat = 14
    static let minimumTopInset: CGFloat = 8

    static var expandedWidth: CGFloat {
        width + (topCornerRadius * 2)
    }

    /// Width of the window — and of the island in both states. A
    /// closed island crowded with wing widgets can outgrow the
    /// expanded shelf; the popup then opens at that same wide size
    /// instead of narrowing to `expandedWidth` and clipping the wing
    /// icons at the island's edges mid-morph.
    static func expandedWindowWidth(closedWidth: CGFloat) -> CGFloat {
        max(expandedWidth, closedWidth)
    }

    /// Content width inside the expanded island: the island shape's
    /// vertical sides sit `topCornerRadius` in from each edge, so the
    /// body is the window width minus both flares (408pt at the
    /// default size, wider when the closed island is wider).
    static func expandedContentWidth(closedWidth: CGFloat) -> CGFloat {
        max(0, expandedWindowWidth(closedWidth: closedWidth) - topCornerRadius * 2)
    }

    /// Fallback size for displays without a physical notch.
    static let fallbackCompactWidth: CGFloat = 200
    static let minimumCompactHeight: CGFloat = 12

    static let headerHeight: CGFloat = 44
    static let mediaBarHeight: CGFloat = 48
    static let timerBarHeight: CGFloat = 46
    static let clipboardBarHeight: CGFloat = 92
    static let intelligenceChatHeight: CGFloat = 296
    /// Bounds for the user-resizable intelligence chat area (dragged
    /// from its bottom edge inside the island).
    static let minimumIntelligenceChatHeight: CGFloat = 200
    static let maximumIntelligenceChatHeight: CGFloat = 600
    static let notepadHeight: CGFloat = 224

    static func clampedIntelligenceChatHeight(_ height: CGFloat) -> CGFloat {
        // Snap to whole points: a fractional chat height made the
        // panel height fractional, and the window origin (rounded
        // down in `panelFrame`) then left a 1px gap between the top
        // of the screen and the island.
        min(max(height.rounded(), minimumIntelligenceChatHeight), maximumIntelligenceChatHeight)
    }
    static let selectionBarHeight: CGFloat = 34
    static let footerHeight: CGFloat = 40
    /// Fixed height of the transient toast pill shown inside the island.
    static let toastHeight: CGFloat = 28
    /// Vertical gap between the toast pill and the footer when expanded.
    static let toastFooterGap: CGFloat = 10
    /// Vertical gap between the island (expanded or collapsed) and the
    /// toast pill that drops below it, in the transparent space under
    /// the island.
    static let toastCollapsedGap: CGFloat = 8
    /// Transparent strip the window always reserves below the island
    /// so the toast pill can sit fully below it — expanded or not —
    /// without the window having to resize when a toast appears.
    static let toastReservedHeight: CGFloat = toastCollapsedGap + toastHeight

    /// Top padding that positions the toast pill just below the
    /// island: below the expanded bubble, and below the collapsed
    /// island/notch while closed.
    static func toastTopPadding(isExpanded: Bool, bubbleHeight: CGFloat, collapsedHeight: CGFloat) -> CGFloat {
        if isExpanded {
            return bubbleHeight + toastCollapsedGap
        }
        return collapsedHeight + toastCollapsedGap
    }
    static let rowHeight: CGFloat = 44
    static let rowSpacing: CGFloat = 2
    static let listPadding: CGFloat = 8
    static let maximumListHeight: CGFloat = 320
    static let emptyListHeight: CGFloat = 152
    static let gridColumns = 3
    static let gridCellHeight: CGFloat = 92
    static let gridCellSpacing: CGFloat = 8
    /// Height of a section header row when items are grouped.
    static let groupHeaderHeight: CGFloat = 24

    /// The height of the scrollable list area for a given number of items.
    /// Grid mode packs `gridColumns` cells per row; `groupCount` section
    /// headers (grouping only) add their height on top.
    static func listHeight(
        forItemCount count: Int,
        viewMode: ShelfViewMode = .list,
        groupCount: Int = 0
    ) -> CGFloat {
        guard count > 0 else { return emptyListHeight }

        let base: CGFloat
        switch viewMode {
        case .list:
            let rows = CGFloat(count) * rowHeight
            let spacing = CGFloat(max(count - 1, 0)) * rowSpacing
            base = rows + spacing + (listPadding * 2)
        case .grid:
            let rowCount = (count + gridColumns - 1) / gridColumns
            let rows = CGFloat(rowCount) * gridCellHeight
            let spacing = CGFloat(max(rowCount - 1, 0)) * gridCellSpacing
            base = rows + spacing + (listPadding * 2)
        }

        let headers = CGFloat(max(0, groupCount)) * (groupHeaderHeight + rowSpacing)
        return min(base + headers, maximumListHeight)
    }

    /// The full panel height, including the header, optional bars, footer, and dividers.
    static func panelHeight(
        forItemCount count: Int,
        mediaCount: Int = 0,
        hasTimer: Bool = false,
        hasSelection: Bool = false,
        hasClipboard: Bool = false,
        hasIntelligenceChat: Bool = false,
        hasDropArea: Bool = true,
        hasNotepad: Bool = false,
        intelligenceChatHeight: CGFloat = ShelfLayout.intelligenceChatHeight,
        viewMode: ShelfViewMode = .list,
        groupCount: Int = 0
    ) -> CGFloat {
        var height = headerHeight + 1 + 1 + footerHeight
        if hasDropArea {
            height += listHeight(forItemCount: count, viewMode: viewMode, groupCount: groupCount)
        }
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
        if hasNotepad {
            height += notepadHeight + 1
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
        hasIntelligenceChat: Bool = false,
        hasDropArea: Bool = true,
        hasNotepad: Bool = false,
        intelligenceChatHeight: CGFloat = ShelfLayout.intelligenceChatHeight,
        viewMode: ShelfViewMode = .list,
        groupCount: Int = 0
    ) -> CGFloat {
        topInset
            + panelHeight(
                forItemCount: count,
                mediaCount: mediaCount,
                hasTimer: hasTimer,
                hasSelection: hasSelection,
                hasClipboard: hasClipboard,
                hasIntelligenceChat: hasIntelligenceChat,
                hasDropArea: hasDropArea,
                hasNotepad: hasNotepad,
                intelligenceChatHeight: intelligenceChatHeight,
                viewMode: viewMode,
                groupCount: groupCount
            )
    }

    /// The window matches the island plus the reserved toast strip
    /// below it (transparent, click-through); there is no shadow padding.
    static func windowSize(
        forItemCount count: Int,
        topInset: CGFloat,
        mediaCount: Int = 0,
        hasTimer: Bool = false,
        hasSelection: Bool = false,
        hasClipboard: Bool = false,
        hasIntelligenceChat: Bool = false,
        hasDropArea: Bool = true,
        hasNotepad: Bool = false,
        intelligenceChatHeight: CGFloat = ShelfLayout.intelligenceChatHeight,
        closedWidth: CGFloat = 0,
        viewMode: ShelfViewMode = .list,
        groupCount: Int = 0
    ) -> CGSize {
        CGSize(
            // A closed island with many widgets can be wider than the
            // expanded shelf; the window grows to fit it (centered),
            // and the popup opens at that width (see ShelfView).
            width: expandedWindowWidth(closedWidth: closedWidth),
            height: bubbleHeight(
                forItemCount: count,
                topInset: topInset,
                mediaCount: mediaCount,
                hasTimer: hasTimer,
                hasSelection: hasSelection,
                hasClipboard: hasClipboard,
                hasIntelligenceChat: hasIntelligenceChat,
                hasDropArea: hasDropArea,
                hasNotepad: hasNotepad,
                intelligenceChatHeight: intelligenceChatHeight,
                viewMode: viewMode,
                groupCount: groupCount
            ) + toastReservedHeight
        )
    }

    /// Fixed gap between wing content and the physical notch. Wing
    /// content hugs the notch side; the user's inset setting controls
    /// the distance to the island's outer edge instead.
    static let closedWingNotchInset: CGFloat = 6
    /// The cat canvas is 12 columns at 1.6pt per pixel.
    static let islandCatPixelWidth: CGFloat = 19.2
    static let islandCatSlotWidth: CGFloat = 44
    static let catPortalHandoffStart: CGFloat = 0.36
    static let catPortalHandoffEnd: CGFloat = 0.64

    /// Reference notch height the automatic layout is tuned for, with the
    /// geometry values it produces at that size. (A current notch Mac
    /// measures a 39pt menu-bar region; the auxiliary notch area alone
    /// reports 38pt, so callers fold the top inset in — see ShelfModel.)
    static let referenceNotchHeight: CGFloat = 39
    static let automaticWingWidth: CGFloat = 54
    // 14pt keeps the outermost widget clear of the island's rounded
    // bottom corners (radius 14) instead of hugging the edge; at 8pt a
    // lone counter/timer on a wing looked glued to the corner.
    static let automaticOuterInset: CGFloat = 14
    static let automaticWidgetSpacing: CGFloat = 8

    /// Automatic closed-island geometry for a given compact (notch) size:
    /// the reference values scaled by the notch height, clamped so very
    /// small/large notches stay sane. Height stays automatic (notch height).
    static func autoClosedIslandGeometry(compactSize: CGSize) -> ClosedIslandGeometry {
        let scale = min(1.4, max(0.8, compactSize.height / referenceNotchHeight))
        return ClosedIslandGeometry(
            wingWidth: (automaticWingWidth * scale).rounded(),
            outerInset: (automaticOuterInset * scale).rounded(),
            widgetSpacing: (automaticWidgetSpacing * scale).rounded(),
            islandHeight: 0
        )
    }

    /// Width of one closed-island wing: content + widget spacing + the
    /// user's outer inset + the notch inset, but at least the user's
    /// wing width setting. Lowering the inset narrows the wing (and the
    /// whole closed island) predictably.
    static func closedWingWidth(
        widgets: [ClosedIslandWidget],
        minimumWidth: CGFloat,
        itemCount: Int = 1,
        padding: CGFloat = 0,
        widgetSpacing: CGFloat = 8,
        mirrorExtra: CGFloat = 0,
        intelligenceActivity: IntelligenceWingActivity = .none,
        batteryShowsPercent: Bool = true
    ) -> CGFloat {
        guard !widgets.isEmpty else { return 0 }

        let content = widgets.reduce(CGFloat(0)) {
            $0
                + $1.contentWidth(
                    itemCount: itemCount,
                    intelligenceActivity: intelligenceActivity,
                    batteryShowsPercent: batteryShowsPercent)
        }
        let spacing = CGFloat(max(0, widgets.count - 1)) * widgetSpacing
        return max(minimumWidth, content + spacing + padding + closedWingNotchInset + mirrorExtra)
    }

    /// Total rendered width of a wing's widget group (content + spacing).
    static func closedWingGroupWidth(
        widgets: [ClosedIslandWidget],
        itemCount: Int = 1,
        widgetSpacing: CGFloat = 8,
        intelligenceActivity: IntelligenceWingActivity = .none,
        batteryShowsPercent: Bool = true
    ) -> CGFloat {
        guard !widgets.isEmpty else { return 0 }

        let content = widgets.reduce(CGFloat(0)) {
            $0
                + $1.contentWidth(
                    itemCount: itemCount,
                    intelligenceActivity: intelligenceActivity,
                    batteryShowsPercent: batteryShowsPercent)
        }
        return content + CGFloat(widgets.count - 1) * widgetSpacing
    }

    /// Extra notch-side gap for each wing so both groups' centers sit at
    /// the same distance from the island's center. Without this, a wider
    /// group (e.g. icon + number) makes its center drift further from the
    /// middle than a single icon on the other side, looking unbalanced.
    static func closedWingMirrorExtras(
        leftWidgets: [ClosedIslandWidget],
        rightWidgets: [ClosedIslandWidget],
        itemCount: Int = 1,
        widgetSpacing: CGFloat = 8,
        intelligenceActivity: IntelligenceWingActivity = .none,
        batteryShowsPercent: Bool = true
    ) -> (left: CGFloat, right: CGFloat) {
        guard !leftWidgets.isEmpty, !rightWidgets.isEmpty else { return (0, 0) }

        let left = closedWingGroupWidth(
            widgets: leftWidgets,
            itemCount: itemCount,
            widgetSpacing: widgetSpacing,
            intelligenceActivity: intelligenceActivity,
            batteryShowsPercent: batteryShowsPercent)
        let right = closedWingGroupWidth(
            widgets: rightWidgets,
            itemCount: itemCount,
            widgetSpacing: widgetSpacing,
            intelligenceActivity: intelligenceActivity,
            batteryShowsPercent: batteryShowsPercent)
        return (max(0, (right - left) / 2), max(0, (left - right) / 2))
    }

    /// Symmetric canvas width around the notch center. Both wings get the
    /// wider wing's width, so content anchored to the notch never moves
    /// when the other wing grows or shrinks.
    static func closedCanvasWidth(compactWidth: CGFloat, leftWingWidth: CGFloat, rightWingWidth: CGFloat) -> CGFloat {
        compactWidth + 2 * max(leftWingWidth, rightWingWidth)
    }

    /// Offsets an asymmetrically sized island so the notch itself remains
    /// centered on the display as either wing changes width.
    static func closedIslandCenterOffset(leftWingWidth: CGFloat, rightWingWidth: CGFloat) -> CGFloat {
        (rightWingWidth - leftWingWidth) / 2
    }

    struct CatPortalPose: Equatable {
        let outgoingCenter: CGFloat
        let incomingCenter: CGFloat
        let reveal: CGFloat
    }

    /// Keeps the cat entirely inside the wings while handing it across the
    /// notch with an overlapping pixel reveal, so neither wing is ever blank.
    static func catPortalPose(
        progress: CGFloat,
        movingRight: Bool,
        leftWingWidth: CGFloat,
        rightWingWidth: CGFloat,
        notchWidth: CGFloat,
        catWidth: CGFloat,
        handoffStart: CGFloat = catPortalHandoffStart,
        handoffEnd: CGFloat = catPortalHandoffEnd
    ) -> CatPortalPose {
        let width = leftWingWidth + notchWidth + rightWingWidth
        let notchStart = leftWingWidth - width / 2
        let notchEnd = leftWingWidth + notchWidth - width / 2
        let halfCat = catWidth / 2
        let leftOuter = -width / 2 + halfCat
        let rightOuter = width / 2 - halfCat
        let leftInner = notchStart - halfCat
        let rightInner = notchEnd + halfCat
        let travel = min(1, max(0, progress))
        let sourceOuter = movingRight ? leftOuter : rightOuter
        let sourceInner = movingRight ? leftInner : rightInner
        let destinationInner = movingRight ? rightInner : leftInner
        let destinationOuter = movingRight ? rightOuter : leftOuter
        let sourceTravel = min(1, travel / handoffStart)
        let destinationTravel = min(1, max(0, (travel - handoffStart) / (1 - handoffStart)))
        let rawReveal = min(1, max(0, (travel - handoffStart) / (handoffEnd - handoffStart)))
        // PixelCatView draws twelve 1.6pt columns; quantizing the wipe to
        // those columns makes the head appear one crisp pixel at a time.
        let reveal = (rawReveal * 12).rounded(.down) / 12

        return CatPortalPose(
            outgoingCenter: sourceOuter + (sourceInner - sourceOuter) * sourceTravel,
            incomingCenter: destinationInner + (destinationOuter - destinationInner) * destinationTravel,
            reveal: reveal
        )
    }

    /// Sleeping cats choose the center of the occupied wing and stay there;
    /// their position is independent of the transit portal's progress map.
    static func sleepingCatCenter(
        progress: CGFloat,
        leftWingWidth: CGFloat,
        rightWingWidth: CGFloat,
        notchWidth: CGFloat
    ) -> CGFloat {
        let width = leftWingWidth + notchWidth + rightWingWidth
        if progress < 0.5 {
            return -width / 2 + leftWingWidth / 2
        }
        return width / 2 - rightWingWidth / 2
    }

    /// Positions the panel flush with the top edge of the selected display.
    static func panelFrame(size: CGSize, screenFrame: CGRect) -> CGRect {
        let x = (screenFrame.midX - size.width / 2).rounded(.down)
        let height = size.height.rounded()
        let y = (screenFrame.maxY - height).rounded(.down)
        return CGRect(x: x, y: y, width: size.width, height: height)
    }

    /// Total closed-island width for the given left/right widget lists.
    static func closedIslandWidth(
        compactWidth: CGFloat,
        leftWidgets: [ClosedIslandWidget],
        rightWidgets: [ClosedIslandWidget],
        minimumWingWidth: CGFloat,
        itemCount: Int = 1,
        padding: CGFloat = 0,
        widgetSpacing: CGFloat = 8,
        intelligenceActivity: IntelligenceWingActivity = .none,
        batteryShowsPercent: Bool = true
    ) -> CGFloat {
        let mirror = closedWingMirrorExtras(
            leftWidgets: leftWidgets,
            rightWidgets: rightWidgets,
            itemCount: itemCount,
            widgetSpacing: widgetSpacing,
            intelligenceActivity: intelligenceActivity,
            batteryShowsPercent: batteryShowsPercent)
        return compactWidth
            + closedWingWidth(
                widgets: leftWidgets,
                minimumWidth: minimumWingWidth,
                itemCount: itemCount,
                padding: padding,
                widgetSpacing: widgetSpacing,
                mirrorExtra: mirror.left,
                intelligenceActivity: intelligenceActivity,
                batteryShowsPercent: batteryShowsPercent)
            + closedWingWidth(
                widgets: rightWidgets,
                minimumWidth: minimumWingWidth,
                itemCount: itemCount,
                padding: padding,
                widgetSpacing: widgetSpacing,
                mirrorExtra: mirror.right,
                intelligenceActivity: intelligenceActivity,
                batteryShowsPercent: batteryShowsPercent)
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
