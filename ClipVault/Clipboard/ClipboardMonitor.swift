import AppKit

/// Payload emitted by `ClipboardMonitor` when new plain text or image data is copied.
nonisolated enum CapturedClipboardPayload: Sendable {
    case text(String)
    case image(pngData: Data, width: Int, height: Int)
}

/// Polls `NSPasteboard.general` independently of the popover UI and emits newly copied text or images.
final class ClipboardMonitor {
    /// Marker pasteboard type used to ignore writes initiated by ClipVault itself.
    static let internalWriteMarkerType = NSPasteboard.PasteboardType("com.clipvault.internal-write")

    private static let legacyFilenamesType = NSPasteboard.PasteboardType("NSFilenamesPboardType")

    private let pasteboard: NSPasteboard
    private let pollInterval: TimeInterval
    private var timer: Timer?
    private var lastObservedChangeCount: Int
    private var isMonitoring = false

    var onPayloadCopied: ((CapturedClipboardPayload) -> Void)?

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

        guard let payload = extractPayload(from: pasteboard) else {
            return
        }

        onPayloadCopied?(payload)
    }

    private func extractPayload(from pasteboard: NSPasteboard) -> CapturedClipboardPayload? {
        guard let types = pasteboard.types else {
            return nil
        }

        // Ignore writes initiated by ClipVault itself.
        if types.contains(Self.internalWriteMarkerType) {
            return nil
        }

        // Ignore file copies from Finder, which attach file URLs and icon/filename representations.
        if types.contains(.fileURL) || types.contains(Self.legacyFilenamesType) {
            return nil
        }

        // Check for copied image data before plain text so browser "Copy Image" captures the image.
        if let imagePayload = extractImagePayload(from: pasteboard, types: types) {
            return imagePayload
        }

        guard types.contains(.string), let text = pasteboard.string(forType: .string) else {
            return nil
        }

        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        return .text(text)
    }

    private func extractImagePayload(
        from pasteboard: NSPasteboard,
        types: [NSPasteboard.PasteboardType]
    ) -> CapturedClipboardPayload? {
        if types.contains(.png), let pngData = pasteboard.data(forType: .png),
           let bitmap = NSBitmapImageRep(data: pngData),
           bitmap.pixelsWide > 0, bitmap.pixelsHigh > 0 {
            return .image(pngData: pngData, width: bitmap.pixelsWide, height: bitmap.pixelsHigh)
        }

        if types.contains(.tiff), let tiffData = pasteboard.data(forType: .tiff),
           let bitmap = NSBitmapImageRep(data: tiffData),
           bitmap.pixelsWide > 0, bitmap.pixelsHigh > 0,
           let pngData = bitmap.representation(using: .png, properties: [:]) {
            return .image(pngData: pngData, width: bitmap.pixelsWide, height: bitmap.pixelsHigh)
        }

        let hasImageUTI = types.contains { type in
            let id = type.rawValue.lowercased()
            return id.contains("image") || id == "public.jpeg" || id == "public.heic" || id == "com.compuserve.gif"
        }

        if hasImageUTI,
           let image = NSImage(pasteboard: pasteboard),
           let tiffData = image.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data: tiffData),
           bitmap.pixelsWide > 0, bitmap.pixelsHigh > 0,
           let pngData = bitmap.representation(using: .png, properties: [:]) {
            return .image(pngData: pngData, width: bitmap.pixelsWide, height: bitmap.pixelsHigh)
        }

        return nil
    }
}
