import CoreGraphics

/// Detects whether the built-in display is being mirrored to another
/// display (AirPlay, cable presentation, screen-share mirroring).
///
/// macOS has no public "a screen-share/presentation is running" API:
/// apps capturing the screen (Zoom, Teams, …) are indistinguishable from
/// ordinary apps. Display mirroring, however, is reported by CoreGraphics
/// and covers presenting to a projector/TV or mirroring into a share.
/// Anything else can be forced from the status-menu Presentation Mode
/// toggle.
enum PresentationDetector {
    static func isDisplayMirroringActive() -> Bool {
        var activeCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &activeCount) == .success, activeCount > 0 else {
            return false
        }

        var displays = [CGDirectDisplayID](repeating: kCGNullDirectDisplay, count: Int(activeCount))
        guard CGGetActiveDisplayList(activeCount, &displays, &activeCount) == .success else {
            return false
        }

        return displays.contains {
            $0 != kCGNullDirectDisplay && CGDisplayMirrorsDisplay($0) != kCGNullDirectDisplay
        }
    }
}
