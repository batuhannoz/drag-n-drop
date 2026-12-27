import SwiftUI

/// Handle length of the bottom corners; higher than a circular arc's 0.55
/// for the continuous ("squircle") look of Apple hardware.
private let smoothing: CGFloat = 0.62

/// The island silhouette: flares slightly outward where it meets the top edge
/// of the screen, with rounded corners at the bottom.
struct IslandShape: Shape {
    var topRadius: CGFloat = ShelfLayout.topCornerRadius
    var bottomRadius: CGFloat = ShelfLayout.bottomCornerRadius

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let topRadius = max(0, min(topRadius, rect.width / 4, rect.height / 2))
        let bottomRadius = max(
            0,
            min(bottomRadius, (rect.width - (topRadius * 2)) / 2, rect.height - topRadius)
        )
        var path = Path()

        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - topRadius, y: rect.minY + topRadius),
            control: CGPoint(x: rect.maxX - topRadius, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - topRadius, y: rect.maxY - bottomRadius))
        path.addCurve(
            to: CGPoint(x: rect.maxX - topRadius - bottomRadius, y: rect.maxY),
            control1: CGPoint(x: rect.maxX - topRadius, y: rect.maxY - bottomRadius * (1 - smoothing)),
            control2: CGPoint(x: rect.maxX - topRadius - bottomRadius * (1 - smoothing), y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX + topRadius + bottomRadius, y: rect.maxY))
        path.addCurve(
            to: CGPoint(x: rect.minX + topRadius, y: rect.maxY - bottomRadius),
            control1: CGPoint(x: rect.minX + topRadius + bottomRadius * (1 - smoothing), y: rect.maxY),
            control2: CGPoint(x: rect.minX + topRadius, y: rect.maxY - bottomRadius * (1 - smoothing))
        )
        path.addLine(to: CGPoint(x: rect.minX + topRadius, y: rect.minY + topRadius))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.minY),
            control: CGPoint(x: rect.minX + topRadius, y: rect.minY)
        )
        path.closeSubpath()

        return path
    }
}

/// The island outline without its top edge, so no hairline is drawn where the
/// island meets the top of the screen.
struct IslandBorderShape: Shape {
    var topRadius: CGFloat = ShelfLayout.topCornerRadius
    var bottomRadius: CGFloat = ShelfLayout.bottomCornerRadius

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let topRadius = max(0, min(topRadius, rect.width / 4, rect.height / 2))
        let bottomRadius = max(
            0,
            min(bottomRadius, (rect.width - (topRadius * 2)) / 2, rect.height - topRadius)
        )
        let inset = rect.insetBy(dx: 0.5, dy: 0.5)
        var path = Path()

        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: inset.minX + topRadius, y: rect.minY + topRadius),
            control: CGPoint(x: inset.minX + topRadius, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: inset.minX + topRadius, y: inset.maxY - bottomRadius))
        path.addCurve(
            to: CGPoint(x: inset.minX + topRadius + bottomRadius, y: inset.maxY),
            control1: CGPoint(x: inset.minX + topRadius, y: inset.maxY - bottomRadius * (1 - smoothing)),
            control2: CGPoint(x: inset.minX + topRadius + bottomRadius * (1 - smoothing), y: inset.maxY)
        )
        path.addLine(to: CGPoint(x: inset.maxX - topRadius - bottomRadius, y: inset.maxY))
        path.addCurve(
            to: CGPoint(x: inset.maxX - topRadius, y: inset.maxY - bottomRadius),
            control1: CGPoint(x: inset.maxX - topRadius - bottomRadius * (1 - smoothing), y: inset.maxY),
            control2: CGPoint(x: inset.maxX - topRadius, y: inset.maxY - bottomRadius * (1 - smoothing))
        )
        path.addLine(to: CGPoint(x: inset.maxX - topRadius, y: rect.minY + topRadius))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: inset.maxX - topRadius, y: rect.minY)
        )

        return path
    }
}
