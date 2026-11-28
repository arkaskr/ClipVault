import AppKit
import Foundation
import Observation

/// Coordinates clipboard monitoring, SQLite persistence, and UI history state.
@Observable
final class ClipboardManager {
    private let databaseManager: DatabaseManager
    private let clipboardMonitor: ClipboardMonitor

    private(set) var entries: [ClipboardEntry] = []
    private(set) var storageBytes: Int64 = 0
    private(set) var storageURL: URL?
    private(set) var lastErrorMessage: String?
    var searchQuery: String = ""

    /// Human-readable on-disk SQLite storage size (e.g. `24 KB`).
    var formattedStorageSize: String {
        ByteCountFormatter.string(fromByteCount: storageBytes, countStyle: .file)
    }

    /// Compact tilde-abbreviated storage path for display in Settings.
    var displayStoragePath: String {
        guard let path = storageURL?.path else {
            return "~/Library/Application Support/ClipVault/clipboard.sqlite"
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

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
        self.storageURL = databaseManager.resolvedDatabaseURL()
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
                await self.refreshStorageSize()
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
                await self.refreshStorageSize()
            } catch {
                self.lastErrorMessage = error.localizedDescription
            }
        }
    }

    /// Returns the number of saved entries copied within `[startDate, endDate]`.
    func entriesCount(from startDate: Date, to endDate: Date) -> Int {
        let lower = min(startDate, endDate)
        let upper = max(startDate, endDate)
        return entries.count { $0.createdAt >= lower && $0.createdAt <= upper }
    }

    /// Deletes all entries copied within `[startDate, endDate]` from UI and SQLite.
    func deleteEntries(from startDate: Date, to endDate: Date) {
        let lower = min(startDate, endDate)
        let upper = max(startDate, endDate)
        entries.removeAll { $0.createdAt >= lower && $0.createdAt <= upper }

        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.databaseManager.deleteEntries(from: lower, to: upper)
                self.lastErrorMessage = nil
                await self.refreshStorageSize()
            } catch {
                self.lastErrorMessage = error.localizedDescription
            }
        }
    }

    /// Removes all saved clipboard history entries from UI and SQLite.
    func clearAllEntries() {
        entries = []

        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.databaseManager.clearAllEntries()
                self.lastErrorMessage = nil
                await self.refreshStorageSize()
            } catch {
                self.lastErrorMessage = error.localizedDescription
            }
        }
    }

    /// Opens Finder with the SQLite database file selected.
    func revealStorageInFinder() {
        guard let url = storageURL ?? databaseManager.resolvedDatabaseURL() else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }

    private func loadInitialEntries() async {
        do {
            let persisted = try await databaseManager.initializeAndFetchEntries()
            lastErrorMessage = nil
            storageURL = databaseManager.resolvedDatabaseURL()
            // Merge any entries captured while initial load was finishing, keeping newest first.
            let existingIDs = Set(persisted.map(\.id))
            let newlyCaptured = entries.filter { !existingIDs.contains($0.id) }
            entries = newlyCaptured + persisted
            await refreshStorageSize()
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
                await self.refreshStorageSize()
            } catch {
                self.lastErrorMessage = error.localizedDescription
            }
        }
    }

    private func refreshStorageSize() async {
        do {
            storageBytes = try await databaseManager.fetchStorageSizeBytes()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }
}
