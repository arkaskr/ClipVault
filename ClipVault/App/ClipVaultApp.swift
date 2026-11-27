import AppKit

/// Application entry point configuring AppKit lifecycle without a default window.
@main
struct ClipVaultApp {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        application.run()
    }
}
