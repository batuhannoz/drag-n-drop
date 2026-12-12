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

    @Test("The window matches the island height exactly, without shadow padding")
    func windowHeightMatchesIsland() {
        let size = ShelfLayout.windowSize(forItemCount: 3, topInset: 24)
        let bubble = ShelfLayout.bubbleHeight(forItemCount: 3, topInset: 24)
        #expect(size.height == bubble)
    }

    @Test("The intelligence chat bar adds its height to the panel")
    func intelligenceChatHeight() {
        let base = ShelfLayout.panelHeight(forItemCount: 0)
        let withChat = ShelfLayout.panelHeight(forItemCount: 0, hasIntelligenceChat: true)
        #expect(withChat == base + ShelfLayout.intelligenceChatHeight + 1)
    }

    @Test("An empty wing has no width and a single widget is at least the minimum width")
    func closedWingWidthMinimum() {
        #expect(ShelfLayout.closedWingWidth(widgets: [], minimumWidth: 54) == 0)
        #expect(ShelfLayout.closedWingWidth(widgets: [.music], minimumWidth: 54) == 54)
        #expect(ShelfLayout.closedWingWidth(widgets: [.music], minimumWidth: 80) == 80)
    }

    @Test("Multiple widgets stretch the wing beyond the target width")
    func closedWingWidthStretches() {
        // timer (31) + battery (44) + 8 spacing + 2×4 floor padding = 91
        let width = ShelfLayout.closedWingWidth(widgets: [.timer, .battery], minimumWidth: 54)
        #expect(width == 91)
        #expect(width > 54)
    }

    @Test("The closed island width sums compact width and both wings")
    func closedIslandWidthSumsWings() {
        // Left: target 54 wins over items (27) + floor padding. Right: 91.
        let width = ShelfLayout.closedIslandWidth(
            compactWidth: 220,
            leftWidgets: [.items],
            rightWidgets: [.timer, .battery],
            minimumWingWidth: 54
        )
        #expect(width == CGFloat(220 + 54 + 91))
    }

    @Test("Wing width follows the target setting and padding adapts")
    func wingWidthFollowsTarget() {
        // Below the target the wing really narrows (down to content + floor).
        let tight = ShelfLayout.closedWingWidth(
            widgets: [.timer, .battery],
            minimumWidth: 0,
            widgetSpacing: 0
        )
        #expect(tight == CGFloat(31 + 44 + 8))

        let spaced = ShelfLayout.closedWingWidth(
            widgets: [.timer, .battery],
            minimumWidth: 0,
            widgetSpacing: 16
        )
        #expect(spaced == CGFloat(31 + 44 + 16 + 8))

        let targeted = ShelfLayout.closedWingWidth(
            widgets: [.timer, .battery],
            minimumWidth: 131,
            widgetSpacing: 16
        )
        #expect(targeted == 131)

        // Effective padding shrinks with the target, honoring the floor.
        let shrunk = ShelfLayout.closedWingEffectivePadding(
            widgets: [.items],
            targetWidth: 36,
            preferredPadding: 14
        )
        #expect(shrunk == 4.5)

        let roomy = ShelfLayout.closedWingEffectivePadding(
            widgets: [.items],
            targetWidth: 200,
            preferredPadding: 14
        )
        #expect(roomy == 14)

        let floored = ShelfLayout.closedWingEffectivePadding(
            widgets: [.items],
            targetWidth: 0,
            preferredPadding: 14
        )
        #expect(floored == ShelfLayout.closedWingMinimumPadding)
    }

    @Test("The items wing grows with the number of digits in the shelf count")
    func itemsWingScalesWithDigits() {
        // items content = 20 + 7 per digit; plus 2×4 floor padding.
        #expect(ShelfLayout.closedWingWidth(widgets: [.items], minimumWidth: 0, itemCount: 5) == 35)
        #expect(ShelfLayout.closedWingWidth(widgets: [.items], minimumWidth: 0, itemCount: 42) == 42)
        #expect(ShelfLayout.closedWingWidth(widgets: [.items], minimumWidth: 0, itemCount: 100) == 49)
    }

    @Test("The window grows horizontally when the closed island is wider than the shelf")
    func windowWidthFollowsClosedIsland() {
        let normal = ShelfLayout.windowSize(forItemCount: 0, topInset: 8)
        #expect(normal.width == ShelfLayout.expandedWidth)

        let wide = ShelfLayout.windowSize(forItemCount: 0, topInset: 8, closedWidth: 600)
        #expect(wide.width == 600)
    }
}
