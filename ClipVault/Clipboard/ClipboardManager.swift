import AppKit
import Combine
import Foundation

/// Filter tab shown below the search bar in the ClipVault popover.
enum ClipboardFilterTab: String, CaseIterable, Identifiable {
    case text = "Text"
    case images = "Images"

    var id: String { rawValue }
}

/// Coordinates clipboard monitoring, SQLite/image persistence, and UI history state.
final class ClipboardManager: ObservableObject {
    private let databaseManager: DatabaseManager
    private let clipboardMonitor: ClipboardMonitor
    private let imageCache = NSCache<NSNumber, NSImage>()

    @Published private(set) var entries: [ClipboardEntry] = []
    @Published private(set) var storageBytes: Int64 = 0
    @Published private(set) var storageURL: URL?
    @Published private(set) var lastErrorMessage: String?
    @Published var searchQuery: String = ""
    @Published var selectedTab: ClipboardFilterTab = .text

    /// Human-readable on-disk SQLite + image storage size (e.g. `24 KB`).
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

    var textEntriesCount: Int {
        entries.filter { $0.kind == .text }.count
    }

    var imageEntriesCount: Int {
        entries.filter { $0.kind == .image }.count
    }

    /// Entries for the active tab, filtered by `searchQuery`, with pinned entries first.
    var filteredEntries: [ClipboardEntry] {
        let targetKind: ClipboardEntryKind = selectedTab == .text ? .text : .image
        let tabEntries = entries.filter { $0.kind == targetKind }
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return tabEntries
        }
        return tabEntries.filter { entry in
            entry.content.localizedCaseInsensitiveContains(trimmed)
                || (entry.dimensionsLabel?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    init(
        databaseManager: DatabaseManager = DatabaseManager(),
        clipboardMonitor: ClipboardMonitor = ClipboardMonitor()
    ) {
        self.databaseManager = databaseManager
        self.clipboardMonitor = clipboardMonitor
        self.storageURL = databaseManager.resolvedDatabaseURL()
        self.imageCache.countLimit = 100
    }

    /// Loads persisted entries and starts background-independent clipboard monitoring.
    func start() {
        clipboardMonitor.onPayloadsCopied = { [weak self] payloads in
            self?.handleCapturedPayloads(payloads)
        }
        clipboardMonitor.start()

        Task { [weak self] in
            await self?.loadInitialEntries()
        }
    }

    /// Stops clipboard monitoring and closes the SQLite database connection on shutdown.
    func stop() {
        clipboardMonitor.onPayloadsCopied = nil
        clipboardMonitor.stop()
        databaseManager.closeSynchronously()
    }

    /// Returns a cached `NSImage` for an image clipboard entry.
    func image(for entry: ClipboardEntry) -> NSImage? {
        guard entry.kind == .image else { return nil }
        let cacheKey = NSNumber(value: entry.id)
        if let cached = imageCache.object(forKey: cacheKey) {
            return cached
        }
        guard let url = databaseManager.imageURL(for: entry),
              let loaded = NSImage(contentsOf: url) else {
            return nil
        }
        imageCache.setObject(loaded, forKey: cacheKey)
        return loaded
    }

    /// Copies the selected entry to the system pasteboard without creating a duplicate capture
    /// and promotes it to the top of its section (pinned or unpinned).
    func prepareEntryForPaste(_ entry: ClipboardEntry) {
        switch entry.kind {
        case .text:
            clipboardMonitor.performInternalWrite { pasteboard in
                pasteboard.clearContents()
                let item = NSPasteboardItem()
                item.setString(entry.content, forType: .string)
                item.setData(Data(), forType: ClipboardMonitor.internalWriteMarkerType)
                pasteboard.writeObjects([item])
            }

        case .image:
            guard let url = databaseManager.imageURL(for: entry),
                  let pngData = try? Data(contentsOf: url) else {
                lastErrorMessage = "Unable to load copied image from storage."
                return
            }
            let tiffData = NSImage(data: pngData)?.tiffRepresentation
            clipboardMonitor.performInternalWrite { pasteboard in
                pasteboard.clearContents()
                let item = NSPasteboardItem()
                item.setData(pngData, forType: .png)
                if let tiffData {
                    item.setData(tiffData, forType: .tiff)
                }
                item.setData(Data(), forType: ClipboardMonitor.internalWriteMarkerType)
                pasteboard.writeObjects([item])
            }
        }

        let now = Date()
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            let updated = entries[index].withUpdated(createdAt: now)
            entries[index] = updated
            entries = sortedEntries(entries)
        }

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

    /// Toggles the starred/pinned state of an entry and moves pinned items to the top.
    func togglePin(_ entry: ClipboardEntry) {
        let newPinnedState = !entry.isPinned
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = entries[index].withUpdated(isPinned: newPinnedState)
            entries = sortedEntries(entries)
        }

        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.databaseManager.setPinned(id: entry.id, isPinned: newPinnedState)
                self.lastErrorMessage = nil
            } catch {
                self.lastErrorMessage = error.localizedDescription
            }
        }
    }

    /// Stores a clip received from a paired Android device, deduplicating by content hash,
    /// and optionally places it directly on the macOS clipboard for immediate `⌘V`.
    func receiveRemoteClip(
        _ clip: IncomingRemoteClip,
        autoCopyToPasteboard: Bool
    ) async -> ClipUploadResponse {
        do {
            if try await databaseManager.entryExists(withContentHash: clip.contentHash) {
                return ClipUploadResponse(status: "ok", deduplicated: true, id: nil)
            }

            let savedEntry: ClipboardEntry
            switch clip.payload {
            case .text(let text):
                savedEntry = try await databaseManager.insertTextEntry(
                    content: text,
                    createdAt: clip.createdAt,
                    source: .android,
                    deviceName: clip.deviceName,
                    contentHash: clip.contentHash
                )
                if autoCopyToPasteboard {
                    clipboardMonitor.performInternalWrite { pasteboard in
                        pasteboard.clearContents()
                        let item = NSPasteboardItem()
                        item.setString(text, forType: .string)
                        item.setData(Data(), forType: ClipboardMonitor.internalWriteMarkerType)
                        pasteboard.writeObjects([item])
                    }
                }

            case .image(let data, let fileExtension, let width, let height):
                savedEntry = try await databaseManager.insertImageEntry(
                    imageData: data,
                    fileExtension: fileExtension,
                    width: width,
                    height: height,
                    createdAt: clip.createdAt,
                    source: .android,
                    deviceName: clip.deviceName,
                    contentHash: clip.contentHash
                )
                if autoCopyToPasteboard {
                    let nsImage = NSImage(data: data)
                    let pngData = fileExtension == "png"
                        ? data
                        : (nsImage?.tiffRepresentation.flatMap {
                            NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:])
                        })
                    let tiffData = nsImage?.tiffRepresentation
                    clipboardMonitor.performInternalWrite { pasteboard in
                        pasteboard.clearContents()
                        let item = NSPasteboardItem()
                        if let pngData {
                            item.setData(pngData, forType: .png)
                        }
                        if let tiffData {
                            item.setData(tiffData, forType: .tiff)
                        }
                        item.setData(Data(), forType: ClipboardMonitor.internalWriteMarkerType)
                        pasteboard.writeObjects([item])
                    }
                }
            }

            lastErrorMessage = nil
            if !entries.contains(where: { $0.id == savedEntry.id }) {
                entries = sortedEntries([savedEntry] + entries)
            }
            await refreshStorageSize()
            return ClipUploadResponse(status: "ok", deduplicated: false, id: savedEntry.id)
        } catch {
            lastErrorMessage = error.localizedDescription
            return ClipUploadResponse(status: "error", deduplicated: false, id: nil)
        }
    }

    /// Removes the entry from the UI immediately and deletes it from SQLite and image storage.
    func deleteEntry(_ entry: ClipboardEntry) {
        entries.removeAll { $0.id == entry.id }
        imageCache.removeObject(forKey: NSNumber(value: entry.id))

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
        return entries.filter { $0.createdAt >= lower && $0.createdAt <= upper }.count
    }

    /// Deletes all entries copied within `[startDate, endDate]` from UI and SQLite.
    func deleteEntries(from startDate: Date, to endDate: Date) {
        let lower = min(startDate, endDate)
        let upper = max(startDate, endDate)
        let removedIDs = entries
            .filter { $0.createdAt >= lower && $0.createdAt <= upper }
            .map(\.id)
        for id in removedIDs {
            imageCache.removeObject(forKey: NSNumber(value: id))
        }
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

    /// Removes all saved clipboard history entries from UI, SQLite, and image storage.
    func clearAllEntries() {
        entries = []
        imageCache.removeAllObjects()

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
            let existingIDs = Set(persisted.map(\.id))
            let newlyCaptured = entries.filter { !existingIDs.contains($0.id) }
            entries = sortedEntries(newlyCaptured + persisted)
            await refreshStorageSize()
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    private func handleCapturedPayloads(_ payloads: [CapturedClipboardPayload]) {
        let baseTimestamp = Date()
        Task { [weak self] in
            guard let self else { return }
            do {
                var inserted: [ClipboardEntry] = []
                for (offset, payload) in payloads.enumerated() {
                    let timestamp = baseTimestamp.addingTimeInterval(TimeInterval(offset) * 0.001)
                    let savedEntry: ClipboardEntry
                    switch payload {
                    case .text(let text):
                        savedEntry = try await self.databaseManager.insertTextEntry(
                            content: text,
                            createdAt: timestamp
                        )
                    case .image(let pngData, let width, let height):
                        savedEntry = try await self.databaseManager.insertImageEntry(
                            pngData: pngData,
                            width: width,
                            height: height,
                            createdAt: timestamp
                        )
                    }
                    if !self.entries.contains(where: { $0.id == savedEntry.id }) {
                        inserted.append(savedEntry)
                    }
                }

                self.lastErrorMessage = nil
                if !inserted.isEmpty {
                    self.entries = self.sortedEntries(inserted.reversed() + self.entries)
                }
                await self.refreshStorageSize()
            } catch {
                self.lastErrorMessage = error.localizedDescription
            }
        }
    }

    private func sortedEntries(_ list: [ClipboardEntry]) -> [ClipboardEntry] {
        list.sorted { lhs, rhs in
            if lhs.isPinned != rhs.isPinned {
                return lhs.isPinned && !rhs.isPinned
            }
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt > rhs.createdAt
            }
            return lhs.id > rhs.id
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
