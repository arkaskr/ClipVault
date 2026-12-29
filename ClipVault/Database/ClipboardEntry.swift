import Foundation

/// Distinguishes between plain-text and image clipboard entries.
nonisolated enum ClipboardEntryKind: String, Codable, Sendable {
    case text
    case image
}

/// Identifies where a clipboard entry originated.
nonisolated enum ClipboardEntrySource: String, Codable, Sendable {
    case local
    case android
}

/// Represents a persisted text or image clipboard history entry.
nonisolated struct ClipboardEntry: Identifiable, Equatable, Hashable, Sendable {
    let id: Int64
    let kind: ClipboardEntryKind
    let content: String
    let imageFilename: String?
    let imageWidth: Int?
    let imageHeight: Int?
    let isPinned: Bool
    let createdAt: Date
    let source: ClipboardEntrySource
    let deviceName: String?
    let contentHash: String?

    init(
        id: Int64,
        kind: ClipboardEntryKind,
        content: String,
        imageFilename: String?,
        imageWidth: Int?,
        imageHeight: Int?,
        isPinned: Bool,
        createdAt: Date,
        source: ClipboardEntrySource = .local,
        deviceName: String? = nil,
        contentHash: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.content = content
        self.imageFilename = imageFilename
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.isPinned = isPinned
        self.createdAt = createdAt
        self.source = source
        self.deviceName = deviceName
        self.contentHash = contentHash
    }

    /// Human-readable pixel dimensions for image entries (e.g. `1920 × 1080`).
    var dimensionsLabel: String? {
        guard let imageWidth, let imageHeight, imageWidth > 0, imageHeight > 0 else {
            return nil
        }
        return "\(imageWidth) × \(imageHeight)"
    }

    func withUpdated(
        isPinned: Bool? = nil,
        createdAt: Date? = nil
    ) -> ClipboardEntry {
        ClipboardEntry(
            id: id,
            kind: kind,
            content: content,
            imageFilename: imageFilename,
            imageWidth: imageWidth,
            imageHeight: imageHeight,
            isPinned: isPinned ?? self.isPinned,
            createdAt: createdAt ?? self.createdAt,
            source: source,
            deviceName: deviceName,
            contentHash: contentHash
        )
    }
}
