import AppKit
import Combine
import SwiftUI

/// Borderless key-capable floating panel used when opening ClipVault at the typing cursor.
private final class CursorPopupPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Owns the persistent menu bar status item, menu bar popover, and floating cursor popup panel.
final class StatusBarController: NSObject, NSPopoverDelegate {
    private static let panelSize = NSSize(width: 420, height: 520)

    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let clipboardManager: ClipboardManager
    private let syncCoordinator: SyncCoordinator
    private let appUpdater: AppUpdater
    private let themeStore: ThemeStore
    private let shortcutStore: ShortcutStore
    private let hotKeyManager: HotKeyManager
    private let uiState = PopoverUIState()

    private var cursorPanel: CursorPopupPanel?
    private var cursorVisualEffectView: NSVisualEffectView?
    private var themeCancellable: AnyCancellable?
    private var previousActiveApplication: NSRunningApplication?
    private var globalMouseMonitor: Any?
    private var localKeyMonitor: Any?
    private var resignActiveObserver: NSObjectProtocol?

    private var isAnyPopupShown: Bool {
        popover.isShown || (cursorPanel?.isVisible == true)
    }

    init(
        clipboardManager: ClipboardManager,
        syncCoordinator: SyncCoordinator,
        appUpdater: AppUpdater,
        themeStore: ThemeStore,
        shortcutStore: ShortcutStore,
        hotKeyManager: HotKeyManager
    ) {
        self.clipboardManager = clipboardManager
        self.syncCoordinator = syncCoordinator
        self.appUpdater = appUpdater
        self.themeStore = themeStore
        self.shortcutStore = shortcutStore
        self.hotKeyManager = hotKeyManager
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        popover = NSPopover()

        super.init()

        configureStatusItem()
        configurePopover()
        observeThemeChanges()
        wireHotKeys()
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
        button.action = #selector(toggleMenuBarPopover(_:))
        button.sendAction(on: [.leftMouseDown])
    }

    private func configurePopover() {
        popover.contentSize = Self.panelSize
        popover.behavior = .applicationDefined
        popover.animates = true
        popover.appearance = themeStore.selectedTheme.nsAppearance
        popover.delegate = self
        popover.contentViewController = NSHostingController(rootView: makeRootView())
    }

    private func makeRootView() -> PopoverContentView {
        PopoverContentView(
            clipboardManager: clipboardManager,
            syncCoordinator: syncCoordinator,
            appUpdater: appUpdater,
            themeStore: themeStore,
            shortcutStore: shortcutStore,
            hotKeyManager: hotKeyManager,
            uiState: uiState,
            onSelectEntry: { [weak self] entry in
                self?.handleSelectEntry(entry)
            },
            onQuitApp: {
                NSApp.terminate(nil)
            }
        )
    }

    private func observeThemeChanges() {
        themeCancellable = themeStore.$selectedTheme
            .receive(on: RunLoop.main)
            .sink { [weak self] theme in
                self?.popover.appearance = theme.nsAppearance
                self?.cursorPanel?.appearance = theme.nsAppearance
            }
    }

    private func wireHotKeys() {
        hotKeyManager.onActionTriggered = { [weak self] action in
            self?.handleGlobalHotKey(action)
        }
    }

    private func handleGlobalHotKey(_ action: ShortcutAction) {
        switch action {
        case .openPopup:
            toggleCursorPopup()
        default:
            if let slotIndex = action.slotIndex {
                pasteEntryAtSlot(slotIndex, fromFrontmostAppIfClosed: !isAnyPopupShown)
            }
        }
    }

    @objc private func toggleMenuBarPopover(_ sender: Any?) {
        if cursorPanel?.isVisible == true {
            closeAllPopups(sender)
            return
        }
        if popover.isShown {
            closeAllPopups(sender)
        } else {
            showMenuBarPopover()
        }
    }

    private func toggleCursorPopup() {
        if popover.isShown || cursorPanel?.isVisible == true {
            closeAllPopups(nil)
        } else {
            showCursorPopup()
        }
    }

    private func showMenuBarPopover() {
        guard let button = statusItem.button else { return }
        capturePreviousApplication()
        prepareOpenUIState()

        activateApp()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        startDismissalMonitors()
        appUpdater.checkIfNeededOnOpen()
    }

    private func showCursorPopup() {
        capturePreviousApplication()
        prepareOpenUIState()

        let panel = ensureCursorPanel()
        let origin = CursorPositionService.popupOrigin(
            forPanelSize: Self.panelSize,
            targetApplication: previousActiveApplication
        )

        panel.appearance = themeStore.selectedTheme.nsAppearance
        panel.setFrame(NSRect(origin: origin, size: Self.panelSize), display: true)

        activateApp()
        panel.makeKeyAndOrderFront(nil)
        startDismissalMonitors()
        appUpdater.checkIfNeededOnOpen()
    }

    private func ensureCursorPanel() -> CursorPopupPanel {
        if let existing = cursorPanel {
            return existing
        }

        let panel = CursorPopupPanel(
            contentRect: NSRect(origin: .zero, size: Self.panelSize),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false

        let visualEffect = NSVisualEffectView(frame: NSRect(origin: .zero, size: Self.panelSize))
        visualEffect.material = .popover
        visualEffect.state = .active
        visualEffect.blendingMode = .behindWindow
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 12
        visualEffect.layer?.masksToBounds = true
        visualEffect.autoresizingMask = [.width, .height]

        let hostingView = NSHostingView(rootView: makeRootView())
        hostingView.frame = visualEffect.bounds
        hostingView.autoresizingMask = [.width, .height]
        visualEffect.addSubview(hostingView)

        panel.contentView = visualEffect
        cursorVisualEffectView = visualEffect
        cursorPanel = panel
        return panel
    }

    private func capturePreviousApplication() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        if frontmost?.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousActiveApplication = frontmost
        }
    }

    private func prepareOpenUIState() {
        uiState.selectedIndex = 0
        uiState.requestSearchFocus()
    }

    private func activateApp() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func handleSelectEntry(_ entry: ClipboardEntry) {
        let targetApp = previousActiveApplication
        previousActiveApplication = nil

        clipboardManager.prepareEntryForPaste(entry)
        closeAllPopups(nil)

        Task {
            await PasteService.pasteIntoApplication(targetApp)
        }
    }

    private func pasteEntryAtSlot(_ index: Int, fromFrontmostAppIfClosed: Bool) {
        let visibleEntries = clipboardManager.filteredEntries
        guard index >= 0, index < visibleEntries.count else { return }

        if fromFrontmostAppIfClosed {
            capturePreviousApplication()
        }
        handleSelectEntry(visibleEntries[index])
    }

    private func closeAllPopups(_ sender: Any?) {
        stopDismissalMonitors()
        if popover.isShown {
            popover.performClose(sender)
        }
        if let panel = cursorPanel, panel.isVisible {
            panel.orderOut(sender)
            resetTransientStateOnClose()
        }
    }

    private func startDismissalMonitors() {
        stopDismissalMonitors()

        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closeAllPopups(nil)
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleLocalKeyDown(event)
        }

        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closeAllPopups(nil)
            }
        }
    }

    private func handleLocalKeyDown(_ event: NSEvent) -> NSEvent? {
        if uiState.isRecordingShortcut {
            return event
        }

        if event.keyCode == 53 { // Escape
            if uiState.isShowingSettings {
                uiState.isShowingSettings = false
                uiState.requestSearchFocus()
            } else {
                closeAllPopups(nil)
            }
            return nil
        }

        if let matchedAction = shortcutStore.matchingPopupAction(for: event) {
            switch matchedAction {
            case .openPopup:
                closeAllPopups(nil)
            case .switchTab:
                clipboardManager.selectedTab = clipboardManager.selectedTab == .text ? .images : .text
                uiState.selectedIndex = 0
            case .openSettings:
                uiState.isShowingSettings.toggle()
            case .clearHistory:
                clipboardManager.clearAllEntries()
            case .quitApp:
                NSApp.terminate(nil)
            default:
                if let slotIndex = matchedAction.slotIndex {
                    pasteEntryAtSlot(slotIndex, fromFrontmostAppIfClosed: false)
                }
            }
            return nil
        }

        if !uiState.isShowingSettings {
            let entries = clipboardManager.filteredEntries
            if !entries.isEmpty {
                switch Int(event.keyCode) {
                case 125: // Down Arrow
                    uiState.selectedIndex = min(uiState.selectedIndex + 1, entries.count - 1)
                    return nil
                case 126: // Up Arrow
                    uiState.selectedIndex = max(uiState.selectedIndex - 1, 0)
                    return nil
                case 36, 76: // Return / Keypad Enter
                    let safeIndex = min(max(uiState.selectedIndex, 0), entries.count - 1)
                    handleSelectEntry(entries[safeIndex])
                    return nil
                default:
                    break
                }
            }
        }

        return event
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
        resetTransientStateOnClose()
    }

    private func resetTransientStateOnClose() {
        previousActiveApplication = nil
        uiState.isShowingSettings = false
        uiState.isRecordingShortcut = false
        uiState.selectedIndex = 0
    }

    func invalidate() {
        stopDismissalMonitors()
        themeCancellable?.cancel()
        themeCancellable = nil
        cursorPanel?.orderOut(nil)
        cursorPanel = nil
        NSStatusBar.system.removeStatusItem(statusItem)
    }
}
