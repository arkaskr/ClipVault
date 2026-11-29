import AppKit

/// Manages the native macOS application lifecycle, clipboard engine, updater, theme, and menu bar integration.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var clipboardManager: ClipboardManager?
    private var appUpdater: AppUpdater?
    private var themeStore: ThemeStore?
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Run as a menu bar utility without a Dock icon or conventional window.
        NSApp.setActivationPolicy(.accessory)

        let manager = ClipboardManager()
        manager.start()
        clipboardManager = manager

        let updater = AppUpdater()
        updater.start()
        appUpdater = updater

        let themes = ThemeStore()
        themeStore = themes

        statusBarController = StatusBarController(
            clipboardManager: manager,
            appUpdater: updater,
            themeStore: themes
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        statusBarController?.invalidate()
        statusBarController = nil

        appUpdater?.stop()
        appUpdater = nil

        clipboardManager?.stop()
        clipboardManager = nil
    }
}
