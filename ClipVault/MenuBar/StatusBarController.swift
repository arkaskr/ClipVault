import AppKit
import Combine
import SwiftUI

/// Owns the persistent menu bar status item and manages popover presentation and dismissal.
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let clipboardManager: ClipboardManager
    private let appUpdater: AppUpdater
    private let themeStore: ThemeStore
    private let uiState = PopoverUIState()
    private var themeCancellable: AnyCancellable?
    private var previousActiveApplication: NSRunningApplication?
    private var globalMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var resignActiveObserver: NSObjectProtocol?

    init(
        clipboardManager: ClipboardManager,
        appUpdater: AppUpdater,
        themeStore: ThemeStore
    ) {
        self.clipboardManager = clipboardManager
        self.appUpdater = appUpdater
        self.themeStore = themeStore
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        popover = NSPopover()

        super.init()

        configureStatusItem()
        configurePopover()
        observeThemeChanges()
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }

        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let image = NSImage(
            systemSymbolName: "clipboard",
            accessibilityDescription: "ClipVault"
        )?.withSymbolConfiguration(symbolConfig)
        image?.isTemplate = true

        button.image = image
        button.imagePosition = .imageOnly
        button.toolTip = "ClipVault"
        button.target = self
        button.action = #selector(togglePopover(_:))
        button.sendAction(on: [.leftMouseDown])
    }

    private func configurePopover() {
        popover.contentSize = NSSize(width: 420, height: 520)
        // Manage dismissal explicitly via event monitors so clicking the status bar button
        // toggles reliably without a transient close-then-reopen race.
        popover.behavior = .applicationDefined
        popover.animates = true
        popover.appearance = themeStore.selectedTheme.nsAppearance
        popover.delegate = self
        popover.contentViewController = NSHostingController(
            rootView: PopoverContentView(
                clipboardManager: clipboardManager,
                appUpdater: appUpdater,
                themeStore: themeStore,
                uiState: uiState,
                onSelectEntry: { [weak self] entry in
                    self?.handleSelectEntry(entry)
                }
            )
        )
    }

    private func observeThemeChanges() {
        themeCancellable = themeStore.$selectedTheme
            .receive(on: RunLoop.main)
            .sink { [weak self] theme in
                self?.popover.appearance = theme.nsAppearance
            }
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            closePopover(sender)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }

        let frontmost = NSWorkspace.shared.frontmostApplication
        if frontmost?.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousActiveApplication = frontmost
        }

        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }

        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        startDismissalMonitors()
        appUpdater.checkIfNeededOnOpen()
    }

    private func handleSelectEntry(_ entry: ClipboardEntry) {
        let targetApp = previousActiveApplication
        previousActiveApplication = nil

        clipboardManager.prepareEntryForPaste(entry)
        closePopover(nil)

        Task {
            await PasteService.pasteIntoApplication(targetApp)
        }
    }

    private func closePopover(_ sender: Any?) {
        stopDismissalMonitors()
        if popover.isShown {
            popover.performClose(sender)
        }
    }

    private func startDismissalMonitors() {
        stopDismissalMonitors()

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePopover(nil)
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                self?.closePopover(nil)
                return nil
            }
            return event
        }

        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closePopover(nil)
            }
        }
    }

    private func stopDismissalMonitors() {
        if let globalMouseMonitor {
            NSEvent.removeMonitor(globalMouseMonitor)
            self.globalMouseMonitor = nil
        }

        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }

        if let resignActiveObserver {
            NotificationCenter.default.removeObserver(resignActiveObserver)
            self.resignActiveObserver = nil
        }
    }

    func popoverDidClose(_ notification: Notification) {
        stopDismissalMonitors()
        previousActiveApplication = nil
        uiState.isShowingSettings = false
    }

    func invalidate() {
        stopDismissalMonitors()
        themeCancellable?.cancel()
        themeCancellable = nil
        NSStatusBar.system.removeStatusItem(statusItem)
    }
}
