import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Interactive shortcut recorder row allowing the user to customize or clear any shortcut.
struct ShortcutRecorderRow: View {
    let action: ShortcutAction
    let currentShortcut: AppShortcut?
    let accentColor: Color
    let requiresModifier: Bool
    let onShortcutChanged: (AppShortcut?) -> Void
    let onRecordingStateChanged: (Bool) -> Void

    @State private var isRecording = false
    @State private var keyMonitor: Any?

    var body: some View {
        HStack(spacing: 8) {
            Text(action.title)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                Button {
                    if isRecording {
                        stopRecording()
                    } else {
                        startRecording()
                    }
                } label: {
                    Text(buttonLabel)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(buttonForeground)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .frame(minWidth: 64)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(buttonBackground)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(buttonBorder, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if currentShortcut != nil && !isRecording {
                    Button {
                        onShortcutChanged(nil)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear shortcut")
                    .accessibilityLabel("Clear shortcut")
                }
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private var buttonLabel: String {
        if isRecording {
            return "Press keys..."
        }
        return currentShortcut?.displayString ?? "None"
    }

    private var buttonForeground: Color {
        if isRecording {
            return accentColor
        }
        return currentShortcut == nil ? .secondary : .primary
    }

    private var buttonBackground: Color {
        if isRecording {
            return accentColor.opacity(0.14)
        }
        return Color.primary.opacity(0.07)
    }

    private var buttonBorder: Color {
        if isRecording {
            return accentColor
        }
        return Color.primary.opacity(0.12)
    }

    private func startRecording() {
        stopRecording()
        isRecording = true
        onRecordingStateChanged(true)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if Int(event.keyCode) == kVK_Escape {
                stopRecording()
                return nil
            }

            let modifiers = event.modifierFlags.intersection([.command, .option, .shift, .control])
            // Ignore bare modifier-only or unmodified key presses when a modifier is required.
            if Self.isModifierKeyCode(Int(event.keyCode)) {
                return nil
            }
            if requiresModifier && modifiers.isEmpty {
                NSSound.beep()
                return nil
            }

            let recorded = AppShortcut(keyCode: UInt32(event.keyCode), modifierFlags: modifiers)
            onShortcutChanged(recorded)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if isRecording {
            isRecording = false
            onRecordingStateChanged(false)
        }
    }

    private static func isModifierKeyCode(_ keyCode: Int) -> Bool {
        switch keyCode {
        case kVK_Command, kVK_RightCommand,
             kVK_Shift, kVK_RightShift,
             kVK_Option, kVK_RightOption,
             kVK_Control, kVK_RightControl,
             kVK_CapsLock, kVK_Function:
            return true
        default:
            return false
        }
    }
}
