import AppKit
import CoreGraphics

/// Detects whether the active application is presenting a full-screen window
/// that covers the given display.
///
/// macOS exposes no public "current Space is full screen" API. Window bounds
/// are public, though: a native full-screen window is layer zero and covers
/// the whole screen frame, including the menu bar area.
enum FullScreenDetector {
    static func isFullScreen(on screen: NSScreen) -> Bool {
        guard
            let frontmost = NSWorkspace.shared.frontmostApplication,
            frontmost.bundleIdentifier != "com.apple.finder",
            frontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else {
            return false
        }

        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        let target = screen.frame
        let tolerance: CGFloat = 3

        for window in windows {
            guard
                let owner = window[kCGWindowOwnerPID as String] as? pid_t,
                owner == frontmost.processIdentifier,
                (window[kCGWindowLayer as String] as? Int) == 0,
                let bounds = window[kCGWindowBounds as String] as? [String: Any],
                let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary)
            else {
                continue
            }

            let coversHorizontally =
                abs(rect.minX - target.minX) <= tolerance
                && abs(rect.width - target.width) <= tolerance
            let coversVertically =
                abs(rect.minY - target.minY) <= tolerance
                && abs(rect.height - target.height) <= tolerance

            if coversHorizontally && coversVertically {
                return true
            }
        }

        return false
    }
}
