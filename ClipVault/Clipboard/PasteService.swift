import AppKit
import ApplicationServices
import CoreGraphics

/// Posts a synthetic Cmd+V paste event to the previously active application.
enum PasteService {
    /// Virtual key code for 'V' on macOS (`kVK_ANSI_V`).
    private static let vKeyCode: CGKeyCode = 0x09

    /// Activates `targetApplication` and posts Cmd+V if Accessibility permission is granted.
    static func pasteIntoApplication(_ targetApplication: NSRunningApplication?) async {
        if let targetApplication {
            if #available(macOS 14.0, *) {
                targetApplication.activate()
            } else {
                targetApplication.activate(options: .activateIgnoringOtherApps)
            }

            let targetPID = targetApplication.processIdentifier
            let deadline = Date().addingTimeInterval(0.25)
            while Date() < deadline {
                if NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID {
                    break
                }
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
        }

        // Allow the target window a brief moment to restore first-responder focus.
        try? await Task.sleep(nanoseconds: 35_000_000)

        guard ensureAccessibilityPermission() else {
            return
        }

        postCommandV()
    }

    private static func ensureAccessibilityPermission() -> Bool {
        if AXIsProcessTrusted() {
            return true
        }

        let promptKey = "AXTrustedCheckOptionPrompt" as CFString
        let options = [promptKey: kCFBooleanTrue as Any] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    private static func postCommandV() {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) else {
            return
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
