import AppKit
import Foundation
import Observation

/// Coordinates clipboard monitoring, SQLite persistence, and UI history state.
@Observable
final class ClipboardManager {
    private let databaseManager: DatabaseManager
    private let clipboardMonitor: ClipboardMonitor

    private(set) var entries: [ClipboardEntry] = []
    private(set) var lastErrorMessage: String?
    var searchQuery: String = ""

    /// Entries filtered instantly by `searchQuery` while preserving descending chronological order.
    var filteredEntries: [ClipboardEntry] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return entries
        }
        return entries.filter { $0.content.localizedCaseInsensitiveContains(trimmed) }
    }

    init(
        databaseManager: DatabaseManager = DatabaseManager(),
        clipboardMonitor: ClipboardMonitor = ClipboardMonitor()
    ) {
        self.databaseManager = databaseManager
        self.clipboardMonitor = clipboardMonitor
    }

    /// Loads persisted entries and starts background-independent clipboard monitoring.
    func start() {
        clipboardMonitor.onTextCopied = { [weak self] copiedText in
            self?.handleCopiedText(copiedText)
        }
        clipboardMonitor.start()

        Task { [weak self] in
            await self?.loadInitialEntries()
        }
    }

    /// Stops clipboard monitoring and closes the SQLite database connection on shutdown.
    func stop() {
        clipboardMonitor.onTextCopied = nil
        clipboardMonitor.stop()
        databaseManager.closeSynchronously()
    }

    /// Copies the selected entry to the system pasteboard without creating a duplicate capture
    /// and promotes the entry back to the top of history.
    func prepareEntryForPaste(_ entry: ClipboardEntry) {
        clipboardMonitor.performInternalWrite { pasteboard in
            pasteboard.clearContents()
            let item = NSPasteboardItem()
            item.setString(entry.content, forType: .string)
            item.setData(Data(), forType: ClipboardMonitor.internalWriteMarkerType)
            pasteboard.writeObjects([item])
        }

        let now = Date()
        entries.removeAll { $0.id == entry.id }
        let promotedEntry = ClipboardEntry(id: entry.id, content: entry.content, createdAt: now)
        entries.insert(promotedEntry, at: 0)

        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.databaseManager.touchEntry(id: entry.id, createdAt: now)
                self.lastErrorMessage = nil
            } catch {
                self.lastErrorMessage = error.localizedDescription
            }
        }
    }

    /// Removes the entry from the UI immediately and deletes it from SQLite.
    func deleteEntry(_ entry: ClipboardEntry) {
        entries.removeAll { $0.id == entry.id }

        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.databaseManager.deleteEntry(id: entry.id)
                self.lastErrorMessage = nil
            } catch {
                self.lastErrorMessage = error.localizedDescription
            }
        }
    }

    private func loadInitialEntries() async {
        do {
            let persisted = try await databaseManager.initializeAndFetchEntries()
            lastErrorMessage = nil
            // Merge any entries captured while initial load was finishing, keeping newest first.
            let existingIDs = Set(persisted.map(\.id))
            let newlyCaptured = entries.filter { !existingIDs.contains($0.id) }
            entries = newlyCaptured + persisted
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    private func handleCopiedText(_ text: String) {
        let timestamp = Date()
        Task { [weak self] in
            guard let self else { return }
            do {
                let savedEntry = try await self.databaseManager.insertEntry(
                    content: text,
                    createdAt: timestamp
                )
                self.lastErrorMessage = nil
                if !self.entries.contains(where: { $0.id == savedEntry.id }) {
                    self.entries.insert(savedEntry, at: 0)
                }
            } catch {
                self.lastErrorMessage = error.localizedDescription
            }
        }
    }
}
