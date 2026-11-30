import AppKit
import Carbon.HIToolbox
import Combine
import Foundation

/// Serializable keyboard shortcut (Carbon virtual keyCode + Cocoa modifier flags).
nonisolated struct AppShortcut: Codable, Equatable, Hashable, Sendable {
    let keyCode: UInt32
    let modifiersRawValue: UInt

    var modifierFlags: NSEvent.ModifierFlags {
        NSEvent.ModifierFlags(rawValue: modifiersRawValue)
            .intersection([.command, .option, .shift, .control])
    }

    var carbonModifiers: UInt32 {
        var result: UInt32 = 0
        let flags = modifierFlags
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        return result
    }

    init(keyCode: UInt32, modifierFlags: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifiersRawValue = modifierFlags
            .intersection([.command, .option, .shift, .control])
            .rawValue
    }

    init(keyCode: Int, modifierFlags: NSEvent.ModifierFlags) {
        self.init(keyCode: UInt32(keyCode), modifierFlags: modifierFlags)
    }

    func matches(event: NSEvent) -> Bool {
        let relevant: NSEvent.ModifierFlags = [.command, .option, .shift, .control]
        return UInt32(event.keyCode) == keyCode
            && event.modifierFlags.intersection(relevant) == modifierFlags
    }

    /// Human-readable macOS shortcut string (e.g. `⌥⇧V`, `⌘1`, `⌥⌘⌫`).
    var displayString: String {
        var result = ""
        let flags = modifierFlags
        if flags.contains(.control) { result += "⌃" }
        if flags.contains(.option) { result += "⌥" }
        if flags.contains(.shift) { result += "⇧" }
        if flags.contains(.command) { result += "⌘" }
        result += Self.keyLabel(for: Int(keyCode))
        return result
    }

    private static func keyLabel(for keyCode: Int) -> String {
        switch keyCode {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0, kVK_ANSI_Keypad0: return "0"
        case kVK_ANSI_1, kVK_ANSI_Keypad1: return "1"
        case kVK_ANSI_2, kVK_ANSI_Keypad2: return "2"
        case kVK_ANSI_3, kVK_ANSI_Keypad3: return "3"
        case kVK_ANSI_4, kVK_ANSI_Keypad4: return "4"
        case kVK_ANSI_5, kVK_ANSI_Keypad5: return "5"
        case kVK_ANSI_6, kVK_ANSI_Keypad6: return "6"
        case kVK_ANSI_7, kVK_ANSI_Keypad7: return "7"
        case kVK_ANSI_8, kVK_ANSI_Keypad8: return "8"
        case kVK_ANSI_9, kVK_ANSI_Keypad9: return "9"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_Grave: return "`"
        case kVK_Return, kVK_ANSI_KeypadEnter: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Space: return "Space"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_Escape: return "⎋"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default: return "Key(\(keyCode))"
        }
    }
}

/// Every customizable keyboard shortcut in ClipVault.
enum ShortcutAction: String, CaseIterable, Identifiable, Codable {
    case openPopup
    case pasteSlot1
    case pasteSlot2
    case pasteSlot3
    case pasteSlot4
    case pasteSlot5
    case pasteSlot6
    case pasteSlot7
    case pasteSlot8
    case pasteSlot9
    case switchTab
    case openSettings
    case clearHistory
    case quitApp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openPopup: return "Open Popup at Cursor"
        case .pasteSlot1: return "Paste Item 1"
        case .pasteSlot2: return "Paste Item 2"
        case .pasteSlot3: return "Paste Item 3"
        case .pasteSlot4: return "Paste Item 4"
        case .pasteSlot5: return "Paste Item 5"
        case .pasteSlot6: return "Paste Item 6"
        case .pasteSlot7: return "Paste Item 7"
        case .pasteSlot8: return "Paste Item 8"
        case .pasteSlot9: return "Paste Item 9"
        case .switchTab: return "Switch Text / Images"
        case .openSettings: return "Open Settings"
        case .clearHistory: return "Clear History"
        case .quitApp: return "Quit ClipVault"
        }
    }

    /// 0-based index for paste slot actions, or `nil` for non-slot actions.
    var slotIndex: Int? {
        switch self {
        case .pasteSlot1: return 0
        case .pasteSlot2: return 1
        case .pasteSlot3: return 2
        case .pasteSlot4: return 3
        case .pasteSlot5: return 4
        case .pasteSlot6: return 5
        case .pasteSlot7: return 6
        case .pasteSlot8: return 7
        case .pasteSlot9: return 8
        default: return nil
        }
    }

    static var pasteSlotActions: [ShortcutAction] {
        [
            .pasteSlot1, .pasteSlot2, .pasteSlot3,
            .pasteSlot4, .pasteSlot5, .pasteSlot6,
            .pasteSlot7, .pasteSlot8, .pasteSlot9,
        ]
    }

    static var utilityActions: [ShortcutAction] {
        [.switchTab, .openSettings, .clearHistory, .quitApp]
    }

    var defaultShortcut: AppShortcut {
        switch self {
        case .openPopup:
            return AppShortcut(keyCode: kVK_ANSI_V, modifierFlags: [.option, .shift])
        case .pasteSlot1:
            return AppShortcut(keyCode: kVK_ANSI_1, modifierFlags: [.command])
        case .pasteSlot2:
            return AppShortcut(keyCode: kVK_ANSI_2, modifierFlags: [.command])
        case .pasteSlot3:
            return AppShortcut(keyCode: kVK_ANSI_3, modifierFlags: [.command])
        case .pasteSlot4:
            return AppShortcut(keyCode: kVK_ANSI_4, modifierFlags: [.command])
        case .pasteSlot5:
            return AppShortcut(keyCode: kVK_ANSI_5, modifierFlags: [.command])
        case .pasteSlot6:
            return AppShortcut(keyCode: kVK_ANSI_6, modifierFlags: [.command])
        case .pasteSlot7:
            return AppShortcut(keyCode: kVK_ANSI_7, modifierFlags: [.command])
        case .pasteSlot8:
            return AppShortcut(keyCode: kVK_ANSI_8, modifierFlags: [.command])
        case .pasteSlot9:
            return AppShortcut(keyCode: kVK_ANSI_9, modifierFlags: [.command])
        case .switchTab:
            return AppShortcut(keyCode: kVK_ANSI_T, modifierFlags: [.command])
        case .openSettings:
            return AppShortcut(keyCode: kVK_ANSI_Comma, modifierFlags: [.command])
        case .clearHistory:
            return AppShortcut(keyCode: kVK_Delete, modifierFlags: [.option, .command])
        case .quitApp:
            return AppShortcut(keyCode: kVK_ANSI_Q, modifierFlags: [.command])
        }
    }
}

/// Persists customizable keyboard shortcuts in `UserDefaults`.
final class ShortcutStore: ObservableObject {
    private static let shortcutsKey = "clipvault.customShortcuts"
    private static let globalQuickPasteKey = "clipvault.globalQuickPasteEnabled"

    @Published private(set) var bindings: [ShortcutAction: AppShortcut?]
    @Published var globalQuickPasteEnabled: Bool {
        didSet {
            UserDefaults.standard.set(globalQuickPasteEnabled, forKey: Self.globalQuickPasteKey)
        }
    }

    init() {
        var resolved: [ShortcutAction: AppShortcut?] = [:]
        for action in ShortcutAction.allCases {
            resolved[action] = action.defaultShortcut
        }

        if let data = UserDefaults.standard.data(forKey: Self.shortcutsKey),
           let decoded = try? JSONDecoder().decode([String: AppShortcut?].self, from: data) {
            for (rawKey, shortcut) in decoded {
                if let action = ShortcutAction(rawValue: rawKey) {
                    resolved[action] = shortcut
                }
            }
        }

        self.bindings = resolved
        self.globalQuickPasteEnabled = UserDefaults.standard.bool(forKey: Self.globalQuickPasteKey)
    }

    func shortcut(for action: ShortcutAction) -> AppShortcut? {
        bindings[action] ?? nil
    }

    func setShortcut(_ shortcut: AppShortcut?, for action: ShortcutAction) {
        if let shortcut {
            // Clear any conflicting shortcut on another action so triggers remain unambiguous.
            for other in ShortcutAction.allCases where other != action {
                if let existing = bindings[other] ?? nil, existing == shortcut {
                    bindings[other] = Optional<AppShortcut>.none
                }
            }
        }
        bindings[action] = shortcut
        persistBindings()
    }

    func resetToDefaults() {
        var reset: [ShortcutAction: AppShortcut?] = [:]
        for action in ShortcutAction.allCases {
            reset[action] = action.defaultShortcut
        }
        bindings = reset
        globalQuickPasteEnabled = false
        persistBindings()
    }

    /// Returns the matching action for a key event inside the open ClipVault popup.
    func matchingPopupAction(for event: NSEvent) -> ShortcutAction? {
        for action in ShortcutAction.allCases where action != .openPopup {
            if let shortcut = shortcut(for: action), shortcut.matches(event: event) {
                return action
            }
        }
        return nil
    }

    private func persistBindings() {
        var rawDict: [String: AppShortcut?] = [:]
        for (action, shortcut) in bindings {
            rawDict[action.rawValue] = shortcut
        }
        if let encoded = try? JSONEncoder().encode(rawDict) {
            UserDefaults.standard.set(encoded, forKey: Self.shortcutsKey)
        }
    }
}
