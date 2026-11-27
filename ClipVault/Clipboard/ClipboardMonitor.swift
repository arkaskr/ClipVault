import AppKit

/// Polls `NSPasteboard.general` independently of the popover UI and emits newly copied plain-text strings.
final class ClipboardMonitor {
    /// Marker pasteboard type used to ignore writes initiated by ClipVault itself.
    static let internalWriteMarkerType = NSPasteboard.PasteboardType("com.clipvault.internal-write")

    private static let legacyFilenamesType = NSPasteboard.PasteboardType("NSFilenamesPboardType")

    private let pasteboard: NSPasteboard
    private let pollInterval: TimeInterval
    private var timer: Timer?
    private var lastObservedChangeCount: Int
    private var isMonitoring = false

    var onTextCopied: ((String) -> Void)?

    init(pasteboard: NSPasteboard = .general, pollInterval: TimeInterval = 0.5) {
        self.pasteboard = pasteboard
        self.pollInterval = pollInterval
        self.lastObservedChangeCount = pasteboard.changeCount
    }

    /// Starts polling for new clipboard changes without capturing whatever is currently on the pasteboard.
    func start() {
        guard !isMonitoring else { return }
        isMonitoring = true

        // Snapshot current changeCount so pre-existing clipboard contents at startup are ignored.
        lastObservedChangeCount = pasteboard.changeCount

        let scheduledTimer = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pollPasteboard()
            }
        }
        scheduledTimer.tolerance = min(0.1, pollInterval * 0.2)
        RunLoop.main.add(scheduledTimer, forMode: .common)
        timer = scheduledTimer
    }

    /// Stops polling and releases the timer.
    func stop() {
        isMonitoring = false
        timer?.invalidate()
        timer = nil
    }

    /// Executes an internal pasteboard write while preventing ClipVault from re-capturing its own write.
    func performInternalWrite(_ writeBlock: (NSPasteboard) -> Void) {
        writeBlock(pasteboard)
        lastObservedChangeCount = pasteboard.changeCount
    }

    private func pollPasteboard() {
        let currentChangeCount = pasteboard.changeCount
        guard currentChangeCount != lastObservedChangeCount else {
            return
        }

        // Record the changeCount immediately so the same clipboard event is never processed twice.
        lastObservedChangeCount = currentChangeCount

        guard let text = extractPlainText(from: pasteboard) else {
            return
        }

        onTextCopied?(text)
    }

    private func extractPlainText(from pasteboard: NSPasteboard) -> String? {
        guard let types = pasteboard.types else {
            return nil
        }

        // Ignore writes initiated by ClipVault itself.
        if types.contains(Self.internalWriteMarkerType) {
            return nil
        }

        // Ignore file copies from Finder, which also attach the filename as plain text.
        if types.contains(.fileURL) || types.contains(Self.legacyFilenamesType) {
            return nil
        }

        // Only capture plain text; ignore image-only or non-text clipboard items.
        guard types.contains(.string), let text = pasteboard.string(forType: .string) else {
            return nil
        }

        // Handle empty clipboard content safely.
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        return text
    }
}
