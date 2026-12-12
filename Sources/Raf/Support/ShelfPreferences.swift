import Foundation

/// Visual style of the floating island background.
enum IslandAppearance: String, CaseIterable, Sendable {
    case pureBlack
    case frostedGlass
    case liquidGlass
}

/// Which display can present the floating island.
enum MultiMonitorBehavior: String, CaseIterable, Sendable {
    case followCursor
    case primaryOnly
}

/// A piece of information that can appear in a closed-island wing.
enum ClosedIslandWidget: String, CaseIterable, Sendable {
    case items
    case timer
    case music
    case calendar
    case battery

    /// Default wing when the user has not customized placement.
    var defaultWing: ClosedIslandWing {
        switch self {
        case .items: return .left
        case .timer, .music, .calendar, .battery: return .right
        }
    }

    /// Default priority before any saved customization.
    static var defaultOrder: [ClosedIslandWidget] {
        [.timer, .music, .calendar, .battery, .items]
    }

    /// Approximate rendered width of this widget's content inside a wing.
    /// Kept close to the actual glyph widths (plus a small safety margin)
    /// so the closed island extends only as far beyond the notch as the
    /// content really needs; the wing adds its 16pt-per-side padding and
    /// the user's minimum wing width on top of this.
    var contentWidth: CGFloat {
        switch self {
        case .items: return 32
        case .timer: return 33
        case .music: return 22
        case .calendar: return 45
        case .battery: return 50
        }
    }

    func title(strings: AppStrings) -> String {
        switch self {
        case .items: return strings.showClosedShelfCount
        case .timer: return strings.showClosedTimer
        case .music: return strings.showClosedMusic
        case .calendar: return strings.showClosedCalendar
        case .battery: return strings.showClosedBattery
        }
    }
}

/// Which closed-island wing a widget lives in.
enum ClosedIslandWing: String, CaseIterable, Sendable {
    case left
    case right
}
