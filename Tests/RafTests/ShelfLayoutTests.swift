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
            ShelfLayout.headerHeight + 1 + ShelfLayout.maximumListHeight + ShelfLayout.sendBarHeight + 1 + 1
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
}
