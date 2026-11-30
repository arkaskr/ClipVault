import AppKit

/// Manages the native macOS application lifecycle, clipboard engine, shortcuts, updater, and menu bar.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var clipboardManager: ClipboardManager?
    private var appUpdater: AppUpdater?
    private var themeStore: ThemeStore?
    private var shortcutStore: ShortcutStore?
    private var hotKeyManager: HotKeyManager?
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

        let shortcuts = ShortcutStore()
        shortcutStore = shortcuts

        let hotKeys = HotKeyManager(shortcutStore: shortcuts)
        hotKeys.start()
        hotKeyManager = hotKeys

        statusBarController = StatusBarController(
            clipboardManager: manager,
            appUpdater: updater,
            themeStore: themes,
            shortcutStore: shortcuts,
            hotKeyManager: hotKeys
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        statusBarController?.invalidate()
        statusBarController = nil

        hotKeyManager?.stop()
        hotKeyManager = nil

        appUpdater?.stop()
        appUpdater = nil

        clipboardManager?.stop()
        clipboardManager = nil
    }
}
