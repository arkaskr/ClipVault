import Carbon.HIToolbox
import Combine
import Foundation

/// Registers global Carbon hotkeys (such as `⌥⇧V`) so ClipVault triggers from any application
/// without leaking characters into the active text field.
final class HotKeyManager {
    private static let signature: OSType = 0x4356484B // 'CVHK'

    private let shortcutStore: ShortcutStore
    private var cancellables: Set<AnyCancellable> = []
    private var eventHandlerRef: EventHandlerRef?
    private var registeredHotKeys: [UInt32: (action: ShortcutAction, ref: EventHotKeyRef)] = [:]
    private var nextHotKeyID: UInt32 = 1
    private var isPaused = false

    var onActionTriggered: ((ShortcutAction) -> Void)?

    init(shortcutStore: ShortcutStore) {
        self.shortcutStore = shortcutStore
    }

    deinit {
        unregisterAllHotKeys()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }

    func start() {
        installHandlerIfNeeded()
        registerConfiguredHotKeys()

        shortcutStore.$bindings
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.registerConfiguredHotKeys()
            }
            .store(in: &cancellables)

        shortcutStore.$globalQuickPasteEnabled
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.registerConfiguredHotKeys()
            }
            .store(in: &cancellables)
    }

    func stop() {
        cancellables.removeAll()
        unregisterAllHotKeys()
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }

    /// Temporarily suspends global hotkeys while the user records a new shortcut in Settings.
    func setPaused(_ paused: Bool) {
        guard isPaused != paused else { return }
        isPaused = paused
        if paused {
            unregisterAllHotKeys()
        } else {
            registerConfiguredHotKeys()
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()
        var installedRef: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            Self.hotKeyCallback,
            1,
            &eventSpec,
            userData,
            &installedRef
        )
        if status == noErr {
            eventHandlerRef = installedRef
        }
    }

    private func registerConfiguredHotKeys() {
        unregisterAllHotKeys()
        guard !isPaused else { return }

        if let openShortcut = shortcutStore.shortcut(for: .openPopup) {
            register(shortcut: openShortcut, for: .openPopup)
        }

        if shortcutStore.globalQuickPasteEnabled {
            for slotAction in ShortcutAction.pasteSlotActions {
                if let shortcut = shortcutStore.shortcut(for: slotAction) {
                    register(shortcut: shortcut, for: slotAction)
                }
            }
        }
    }

    private func register(shortcut: AppShortcut, for action: ShortcutAction) {
        let hotKeyIDValue = nextHotKeyID
        nextHotKeyID &+= 1
        if nextHotKeyID == 0 {
            nextHotKeyID = 1
        }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: hotKeyIDValue)
        var hotKeyRef: EventHotKeyRef?

        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        if status == noErr, let hotKeyRef {
            registeredHotKeys[hotKeyIDValue] = (action, hotKeyRef)
        }
    }

    private func unregisterAllHotKeys() {
        for entry in registeredHotKeys.values {
            UnregisterEventHotKey(entry.ref)
        }
        registeredHotKeys.removeAll()
    }

    private func handleHotKey(id: UInt32) {
        guard !isPaused, let entry = registeredHotKeys[id] else { return }
        onActionTriggered?(entry.action)
    }

    private nonisolated static let hotKeyCallback: EventHandlerUPP = { _, event, userData in
        guard let event, let userData else {
            return OSStatus(eventNotHandledErr)
        }

        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == noErr, hotKeyID.signature == HotKeyManager.signature else {
            return OSStatus(eventNotHandledErr)
        }

        let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
        let idValue = hotKeyID.id
        Task { @MainActor in
            manager.handleHotKey(id: idValue)
        }
        return noErr
    }
}
