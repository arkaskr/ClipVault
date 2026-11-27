import Foundation

/// Represents a persisted plain-text clipboard history entry.
nonisolated struct ClipboardEntry: Identifiable, Equatable, Hashable, Sendable {
    let id: Int64
    let content: String
    let createdAt: Date

    /// Formats `createdAt` into a concise, human-readable local timestamp.
    var formattedTimestamp: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(createdAt) {
            return createdAt.formatted(date: .omitted, time: .shortened)
        } else if calendar.isDateInYesterday(createdAt) {
            let time = createdAt.formatted(date: .omitted, time: .shortened)
            return "Yesterday, \(time)"
        } else {
            return createdAt.formatted(date: .abbreviated, time: .shortened)
        }
    }
}
