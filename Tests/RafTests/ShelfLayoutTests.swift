import CoreGraphics
import Testing

@testable import Raf

@Suite("Shelf layout")
struct ShelfLayoutTests {
    @Test("An empty shelf uses the empty state height")
    func emptyShelfHeight() {
        #expect(ShelfLayout.listHeight(forItemCount: 0) == ShelfLayout.emptyListHeight)
        let expected: CGFloat =
            ShelfLayout.headerHeight + 1 + ShelfLayout.emptyListHeight + 1 + ShelfLayout.footerHeight
        #expect(ShelfLayout.panelHeight(forItemCount: 0) == expected)
    }

    @Test("One item produces a compact list")
    func singleItemHeight() {
        let expected: CGFloat = ShelfLayout.rowHeight + (ShelfLayout.listPadding * 2)
        #expect(ShelfLayout.listHeight(forItemCount: 1) == expected)
    }

    @Test("Multiple items grow by one row and one gap each")
    func multipleItemHeight() {
        let singleRow: CGFloat = ShelfLayout.rowHeight + (ShelfLayout.listPadding * 2)
        let expected: CGFloat = singleRow + (ShelfLayout.rowHeight + ShelfLayout.rowSpacing) * 3
        #expect(ShelfLayout.listHeight(forItemCount: 4) == expected)
    }

    @Test("The list height is capped so the panel stays on screen")
    func cappedListHeight() {
        #expect(ShelfLayout.listHeight(forItemCount: 100) == ShelfLayout.maximumListHeight)
        let expected: CGFloat =
            ShelfLayout.headerHeight + 1 + ShelfLayout.maximumListHeight + 1
            + ShelfLayout.footerHeight
        #expect(ShelfLayout.panelHeight(forItemCount: 100) == expected)
    }

    @Test("The island grows from the top inset")
    func bubbleHeightIncludesTopInset() {
        let inset: CGFloat = 38
        let expected = inset + ShelfLayout.panelHeight(forItemCount: 2)
        #expect(ShelfLayout.bubbleHeight(forItemCount: 2, topInset: inset) == expected)
    }

    @Test("The closed island matches the physical notch")
    func compactIslandMatchesNotch() {
        let size = ShelfLayout.compactSize(
            notchWidth: 220,
            notchHeight: 38,
            fallbackHeight: 39
        )
        #expect(size == CGSize(width: 220, height: 38))
    }

    @Test("Displays without a notch fall back to a wide, short bar")
    func compactIslandFallback() {
        let size = ShelfLayout.compactSize(
            notchWidth: nil,
            notchHeight: nil,
            fallbackHeight: 39
        )
        #expect(size.width == ShelfLayout.fallbackCompactWidth)
        #expect(size.height == 39)
        #expect(size.width > size.height * 4)
    }

    @Test("The window matches the expanded island width including top corner flares")
    func fixedWidth() {
        #expect(ShelfLayout.windowSize(forItemCount: 0, topInset: 8).width == ShelfLayout.expandedWidth)
        #expect(ShelfLayout.windowSize(forItemCount: 10, topInset: 38).width == ShelfLayout.expandedWidth)
        #expect(ShelfLayout.expandedWidth == ShelfLayout.width + (ShelfLayout.topCornerRadius * 2))
    }

    @Test("The window matches the island height plus the reserved toast strip")
    func windowHeightMatchesIsland() {
        let size = ShelfLayout.windowSize(forItemCount: 3, topInset: 24)
        let bubble = ShelfLayout.bubbleHeight(forItemCount: 3, topInset: 24)
        #expect(size.height == bubble + ShelfLayout.toastReservedHeight)
    }

    @Test("The intelligence chat bar adds its height to the panel")
    func intelligenceChatHeight() {
        let base = ShelfLayout.panelHeight(forItemCount: 0)
        let withChat = ShelfLayout.panelHeight(forItemCount: 0, hasIntelligenceChat: true)
        #expect(withChat == base + ShelfLayout.intelligenceChatHeight + 1)
    }

    @Test("A custom intelligence chat height replaces the default in the panel")
    func customIntelligenceChatHeight() {
        let base = ShelfLayout.panelHeight(forItemCount: 0, hasIntelligenceChat: true)
        let taller = ShelfLayout.panelHeight(
            forItemCount: 0, hasIntelligenceChat: true, intelligenceChatHeight: 420)
        #expect(taller == base - ShelfLayout.intelligenceChatHeight + 420)
        #expect(ShelfLayout.clampedIntelligenceChatHeight(50) == ShelfLayout.minimumIntelligenceChatHeight)
        #expect(ShelfLayout.clampedIntelligenceChatHeight(5000) == ShelfLayout.maximumIntelligenceChatHeight)
        // Whole points only: a fractional height left a 1px gap
        // between the screen top and the island.
        #expect(ShelfLayout.clampedIntelligenceChatHeight(296.4) == 296)
        #expect(ShelfLayout.clampedIntelligenceChatHeight(296.6) == 297)
    }

    @Test("Closing the drop area removes the list height; the notepad adds its own")
    func dropAreaAndNotepadHeights() {
        let withList = ShelfLayout.panelHeight(forItemCount: 3)
        let withoutList = ShelfLayout.panelHeight(forItemCount: 3, hasDropArea: false)
        #expect(withList == withoutList + ShelfLayout.listHeight(forItemCount: 3))

        let withNotepad = ShelfLayout.panelHeight(forItemCount: 3, hasNotepad: true)
        #expect(withNotepad == withList + ShelfLayout.notepadHeight + 1)
    }

    @Test("An empty wing has no width and a single widget is at least the minimum width")
    func closedWingWidthMinimum() {
        #expect(ShelfLayout.closedWingWidth(widgets: [], minimumWidth: 54) == 0)
        #expect(ShelfLayout.closedWingWidth(widgets: [.music], minimumWidth: 54) == 54)
        #expect(ShelfLayout.closedWingWidth(widgets: [.music], minimumWidth: 80) == 80)
    }

    @Test("Multiple widgets stretch the wing beyond the target width")
    func closedWingWidthStretches() {
        // timer (31) + battery (44) + 8 spacing + 0 inset + 6 notch inset = 89
        let width = ShelfLayout.closedWingWidth(widgets: [.timer, .battery], minimumWidth: 54)
        #expect(width == 89)
        #expect(width > 54)
    }

    @Test("Both wings share one width and open a lane for the cat")
    func wingSlotIsMirrored() {
        #expect(ShelfLayout.closedWingSlotWidth(left: 33, right: 89, catVisible: false) == 89)
        #expect(ShelfLayout.closedWingSlotWidth(left: 0, right: 0, catVisible: false) == 0)
        #expect(
            ShelfLayout.closedWingSlotWidth(left: 33, right: 89, catVisible: true)
                == 89 + ShelfLayout.catLaneWidth)
        #expect(ShelfLayout.closedWingSlotWidth(left: 0, right: 0, catVisible: true) == 40)
    }

    @Test("Wing width follows content, inset, spacing, and the target setting")
    func wingWidthFollowsTarget() {
        #expect(ShelfLayout.closedWingNotchInset == 6)

        let tight = ShelfLayout.closedWingWidth(
            widgets: [.timer, .battery],
            minimumWidth: 0,
            padding: 0,
            widgetSpacing: 0
        )
        #expect(tight == CGFloat(31 + 44 + 6))

        let spaced = ShelfLayout.closedWingWidth(
            widgets: [.timer, .battery],
            minimumWidth: 0,
            padding: 0,
            widgetSpacing: 16
        )
        #expect(spaced == CGFloat(31 + 44 + 16 + 6))

        let padded = ShelfLayout.closedWingWidth(
            widgets: [.timer, .battery],
            minimumWidth: 0,
            padding: 20,
            widgetSpacing: 16
        )
        #expect(padded == CGFloat(31 + 44 + 16 + 20 + 6))

        let targeted = ShelfLayout.closedWingWidth(
            widgets: [.timer, .battery],
            minimumWidth: 131,
            padding: 20,
            widgetSpacing: 16
        )
        #expect(targeted == 131)
    }

    @Test("The intelligence wing sizes to the cat form actually drawn")
    func intelligenceWingSizesPerActivity() {
        // Working: cat + yarn (29); celebrating: cat + hearts (44);
        // failed: cat + Zzz (30) — each plus 8pt centering padding
        // per side, plus the 6pt notch inset, no outer padding.
        #expect(
            ShelfLayout.closedWingWidth(
                widgets: [.intelligence], minimumWidth: 0, padding: 0,
                intelligenceActivity: .working) == 51)
        #expect(
            ShelfLayout.closedWingWidth(
                widgets: [.intelligence], minimumWidth: 0, padding: 0,
                intelligenceActivity: .finished(succeeded: true)) == 66)
        #expect(
            ShelfLayout.closedWingWidth(
                widgets: [.intelligence], minimumWidth: 0, padding: 0,
                intelligenceActivity: .finished(succeeded: false)) == 52)
    }

    @Test("The battery wing does not reserve space for a hidden percent label")
    func batteryWingSizesPerLabelVisibility() {
        #expect(
            ShelfLayout.closedWingWidth(
                widgets: [.battery], minimumWidth: 0, padding: 0,
                batteryShowsPercent: true) == 50)
        #expect(
            ShelfLayout.closedWingWidth(
                widgets: [.battery], minimumWidth: 0, padding: 0,
                batteryShowsPercent: false) == 28)
    }

    @Test("The items wing grows with the number of digits in the shelf count")
    func itemsWingScalesWithDigits() {
        // items content = 20 + 7 per digit; plus 0 inset + 6 notch inset.
        #expect(ShelfLayout.closedWingWidth(widgets: [.items], minimumWidth: 0, itemCount: 5) == 33)
        #expect(ShelfLayout.closedWingWidth(widgets: [.items], minimumWidth: 0, itemCount: 42) == 40)
        #expect(ShelfLayout.closedWingWidth(widgets: [.items], minimumWidth: 0, itemCount: 100) == 47)
    }

    @Test("Automatic geometry scales with notch height and clamps")
    func automaticGeometry() {
        // Reference notch (39pt tall): the tuned reference values.
        let reference = ShelfLayout.autoClosedIslandGeometry(compactSize: CGSize(width: 220, height: 39))
        #expect(reference == ClosedIslandGeometry(wingWidth: 54, outerInset: 14, widgetSpacing: 8, islandHeight: 0))

        // Very small notch: scale clamps at 0.8 so content still fits.
        let small = ShelfLayout.autoClosedIslandGeometry(compactSize: CGSize(width: 180, height: 10))
        #expect(small == ClosedIslandGeometry(wingWidth: 43, outerInset: 11, widgetSpacing: 6, islandHeight: 0))

        // Very large notch: scale clamps at 1.4.
        let large = ShelfLayout.autoClosedIslandGeometry(compactSize: CGSize(width: 320, height: 100))
        #expect(large == ClosedIslandGeometry(wingWidth: 76, outerInset: 20, widgetSpacing: 11, islandHeight: 0))
    }

    @Test("The toast drops just below the island, expanded or collapsed")
    func toastPadding() {
        let bubble: CGFloat = 300
        let collapsed: CGFloat = 38

        // Expanded: pill starts just below the island bubble, in the
        // reserved toast strip under it.
        let expanded = ShelfLayout.toastTopPadding(
            isExpanded: true, bubbleHeight: bubble, collapsedHeight: collapsed)
        #expect(expanded == bubble + ShelfLayout.toastCollapsedGap)
        #expect(expanded + ShelfLayout.toastHeight == bubble + ShelfLayout.toastReservedHeight)

        // Collapsed: pill starts just below the collapsed island/notch.
        let closed = ShelfLayout.toastTopPadding(
            isExpanded: false, bubbleHeight: bubble, collapsedHeight: collapsed)
        #expect(closed == collapsed + ShelfLayout.toastCollapsedGap)
        #expect(closed + ShelfLayout.toastHeight < bubble + ShelfLayout.toastReservedHeight)
    }

    @Test("The window grows horizontally when the closed island is wider than the shelf")
    func windowWidthFollowsClosedIsland() {
        let normal = ShelfLayout.windowSize(forItemCount: 0, topInset: 8)
        #expect(normal.width == ShelfLayout.expandedWidth)

        let wide = ShelfLayout.windowSize(forItemCount: 0, topInset: 8, closedWidth: 600)
        #expect(wide.width == 600)
    }

    @Test("The expanded island adopts the wide closed size instead of narrowing and clipping wings")
    func expandedIslandFollowsWideClosedIsland() {
        // Normal closed island: popup is the classic shelf size.
        #expect(ShelfLayout.expandedWindowWidth(closedWidth: 300) == ShelfLayout.expandedWidth)
        #expect(ShelfLayout.expandedContentWidth(closedWidth: 300) == ShelfLayout.width)

        // Crowded closed island (600pt canvas): the popup opens at the
        // same 600pt — never narrower than the wing icons it contains —
        // with the body inset by the shape's top flares on both sides.
        #expect(ShelfLayout.expandedWindowWidth(closedWidth: 600) == 600)
        #expect(
            ShelfLayout.expandedContentWidth(closedWidth: 600)
                == 600 - ShelfLayout.topCornerRadius * 2)
        #expect(ShelfLayout.expandedContentWidth(closedWidth: 0) == ShelfLayout.width)
    }

    @Test("Changing wing sides keeps the notch centered")
    func wingSwitchKeepsNotchCentered() {
        let compact: CGFloat = 220
        let leftWidth = ShelfLayout.closedWingWidth(widgets: [.items], minimumWidth: 0)
        let rightWidth = ShelfLayout.closedWingWidth(widgets: [.timer], minimumWidth: 0)

        let leftOffset = ShelfLayout.closedIslandCenterOffset(
            leftWingWidth: leftWidth,
            rightWingWidth: rightWidth
        )
        let notchCenterAfterLeftToRightSwitch =
            leftOffset
            + (leftWidth + compact / 2)
            - (leftWidth + compact + rightWidth) / 2
        #expect(notchCenterAfterLeftToRightSwitch == 0)

        let reversedOffset = ShelfLayout.closedIslandCenterOffset(
            leftWingWidth: rightWidth,
            rightWingWidth: leftWidth
        )
        #expect(reversedOffset == -leftOffset)
    }

    @Test("Panel frames stay centered at the top of either monitor")
    func panelFrameAcrossMonitors() {
        let panelSize = CGSize(width: 500, height: 300.6)
        let primary = ShelfLayout.panelFrame(
            size: panelSize,
            screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982)
        )
        #expect(primary == CGRect(x: 506, y: 681, width: 500, height: 301))

        let secondary = ShelfLayout.panelFrame(
            size: panelSize,
            screenFrame: CGRect(x: -1920, y: -200, width: 1920, height: 1080)
        )
        #expect(secondary == CGRect(x: -1210, y: 579, width: 500, height: 301))
    }

    @Test("A quick reopen invalidates the pending close completion")
    func rapidOpenCloseTransitionGate() {
        var gate = PanelTransitionGate()
        let close = gate.begin()
        let reopen = gate.begin()
        #expect(!gate.isCurrent(close))
        #expect(gate.isCurrent(reopen))

        let nextClose = gate.begin()
        #expect(!gate.isCurrent(reopen))
        #expect(gate.isCurrent(nextClose))
    }

    @Test("The cat hides behind the notch and stops inside its own lane")
    func catCenterStaysOutOfWidgets() {
        let notch: CGFloat = 220
        let halfCat = ShelfLayout.islandCatPixelWidth / 2
        for side: CGFloat in [-1, 1] {
            let hidden = ShelfLayout.catCenter(side: side, depth: 0, notchWidth: notch)
            #expect(abs(hidden) + halfCat <= notch / 2 + 0.001)

            let out = ShelfLayout.catCenter(side: side, depth: 1, notchWidth: notch)
            #expect(abs(out) - halfCat >= notch / 2)
            #expect(abs(out) + halfCat <= notch / 2 + ShelfLayout.catLaneWidth)
            #expect(out * side > 0)
        }
    }
}
