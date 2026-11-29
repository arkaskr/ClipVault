import Foundation

/// Distinguishes between plain-text and image clipboard entries.
nonisolated enum ClipboardEntryKind: String, Codable, Sendable {
    case text
    case image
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
            createdAt: createdAt ?? self.createdAt
        )
    }
}
