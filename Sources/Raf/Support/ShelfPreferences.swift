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

    /// Width of this widget's content inside a wing, before the user's
    /// wing-width setting scales the whole wing.
    var contentWidth: CGFloat {
        switch self {
        case .items: return 48
        case .timer: return 52
        case .music: return 26
        case .calendar: return 64
        case .battery: return 62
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
