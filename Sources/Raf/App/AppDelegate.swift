import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: ShelfController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = ShelfController()
        self.controller = controller
        controller.start()

        // Show the shelf once on launch so the app is immediately discoverable.
        Task { @MainActor [weak controller] in
            try? await Task.sleep(for: .milliseconds(450))
            controller?.showInitially()
        }

    }

    func applicationWillTerminate(_ notification: Notification) {
        controller?.stop()
    }
}
