import AppKit

/// Entry point for the menu-bar-only application.
///
/// `Raf` is an accessory application: it has no Dock icon and lives in the
/// menu bar. The application delegate owns the shelf controller, which keeps
/// the floating panel, status item, and hover monitor alive for the lifetime
/// of the process.
@main
enum RafApp {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()

        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()

        // Keep the delegate alive until the application exits.
        withExtendedLifetime(delegate) {}
    }
}
