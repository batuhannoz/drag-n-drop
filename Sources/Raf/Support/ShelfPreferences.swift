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
