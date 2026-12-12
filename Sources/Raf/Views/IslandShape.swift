import SwiftUI

/// The island silhouette: square at the top so it merges with the top edge of
/// the screen, with rounded corners only at the bottom.
struct IslandShape: Shape {
    var radius: CGFloat = ShelfLayout.bottomCornerRadius

    func path(in rect: CGRect) -> Path {
        let radius = max(0, min(radius, min(rect.width, rect.height) / 2))
        var path = Path()

        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - radius, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - radius),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        path.closeSubpath()

        return path
    }
}

/// The island outline without its top edge, so no hairline is drawn where the
/// island meets the top of the screen.
struct IslandBorderShape: Shape {
    var radius: CGFloat = ShelfLayout.bottomCornerRadius

    func path(in rect: CGRect) -> Path {
        let radius = max(0, min(radius, min(rect.width, rect.height) / 2))
        let inset = rect.insetBy(dx: 0.5, dy: 0.5)
        var path = Path()

        path.move(to: CGPoint(x: inset.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: inset.minX, y: inset.maxY - radius))
        path.addQuadCurve(
            to: CGPoint(x: inset.minX + radius, y: inset.maxY),
            control: CGPoint(x: inset.minX, y: inset.maxY)
        )
        path.addLine(to: CGPoint(x: inset.maxX - radius, y: inset.maxY))
        path.addQuadCurve(
            to: CGPoint(x: inset.maxX, y: inset.maxY - radius),
            control: CGPoint(x: inset.maxX, y: inset.maxY)
        )
        path.addLine(to: CGPoint(x: inset.maxX, y: rect.minY))

        return path
    }
}
