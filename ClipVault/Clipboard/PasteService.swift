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
            targetApplication.activate()

            let targetPID = targetApplication.processIdentifier
            let deadline = ContinuousClock.now + .milliseconds(250)
            while ContinuousClock.now < deadline {
                if NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID {
                    break
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
        }

        // Allow the target window a brief moment to restore first-responder focus.
        try? await Task.sleep(for: .milliseconds(35))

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
