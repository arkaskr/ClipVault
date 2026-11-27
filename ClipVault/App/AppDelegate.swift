import AppKit

/// Manages the native macOS application lifecycle, clipboard engine, and menu bar integration.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var clipboardManager: ClipboardManager?
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Run as a menu bar utility without a Dock icon or conventional window.
        NSApp.setActivationPolicy(.accessory)

        let manager = ClipboardManager()
        manager.start()
        clipboardManager = manager

        statusBarController = StatusBarController(clipboardManager: manager)
    }

    func applicationWillTerminate(_ notification: Notification) {
        statusBarController?.invalidate()
        statusBarController = nil

        clipboardManager?.stop()
        clipboardManager = nil
    }
}
