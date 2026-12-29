import Foundation
import SQLite3

/// Errors surfaced by `DatabaseManager` during SQLite setup or queries.
nonisolated enum DatabaseError: Error, LocalizedError, Sendable {
    case applicationSupportUnavailable
    case databaseNotOpen
    case openFailed(code: Int32, message: String)
    case prepareFailed(code: Int32, message: String)
    case executionFailed(code: Int32, message: String)

    var errorDescription: String? {
        switch self {
        case .applicationSupportUnavailable:
            return "Unable to locate the macOS Application Support directory."
        case .databaseNotOpen:
            return "The SQLite database connection is not open."
        case .openFailed(let code, let message):
            return "Failed to open SQLite database (\(code)): \(message)"
        case .prepareFailed(let code, let message):
            return "Failed to prepare SQLite statement (\(code)): \(message)"
        case .executionFailed(let code, let message):
            return "Failed to execute SQLite statement (\(code)): \(message)"
        }
    }
}

/// Thread-safe, off-main-thread SQLite and image-store persistence manager for clipboard history.
nonisolated final class DatabaseManager: @unchecked Sendable {
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private let databaseURL: URL?
    private let queue = DispatchQueue(label: "com.clipvault.database", qos: .userInitiated)
    private var db: OpaquePointer?

    init(databaseURL: URL? = nil) {
        self.databaseURL = databaseURL
    }

    deinit {
        closeSynchronously()
    }

    /// Opens the SQLite database (creating directories and migrating schema if needed) and loads entries.
    func initializeAndFetchEntries() async throws -> [ClipboardEntry] {
        try await performOnQueue {
            try self.openIfNeededLocked()
            return try self.fetchEntriesLocked(matching: nil)
        }
    }

    /// Inserts a new plain-text clipboard entry inside a transaction and returns the stored model.
    func insertTextEntry(
        content: String,
        createdAt: Date = Date(),
        source: ClipboardEntrySource = .local,
        deviceName: String? = nil,
        contentHash: String? = nil
    ) async throws -> ClipboardEntry {
        try await performOnQueue {
            try self.openIfNeededLocked()
            guard let connection = self.db else {
                throw DatabaseError.databaseNotOpen
            }

            return try self.inTransactionLocked(on: connection) {
                try self.insertRowLocked(
                    on: connection,
                    kind: .text,
                    content: content,
                    imageFilename: nil,
                    imageWidth: nil,
                    imageHeight: nil,
                    isPinned: false,
                    createdAt: createdAt,
                    source: source,
                    deviceName: deviceName,
                    contentHash: contentHash
                )
            }
        }
    }

    /// Saves image bytes under `images/` (preserving extension such as `png` or `jpg`) and inserts a matching SQLite row.
    func insertImageEntry(
        imageData: Data,
        fileExtension: String = "png",
        width: Int,
        height: Int,
        createdAt: Date = Date(),
        source: ClipboardEntrySource = .local,
        deviceName: String? = nil,
        contentHash: String? = nil
    ) async throws -> ClipboardEntry {
        try await performOnQueue {
            try self.openIfNeededLocked()
            guard let connection = self.db else {
                throw DatabaseError.databaseNotOpen
            }

            let sanitizedExt = fileExtension.lowercased().trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
            let resolvedExt = sanitizedExt.isEmpty ? "png" : sanitizedExt
            let imagesDir = try self.resolveImagesDirectoryURL()
            let filename = "\(UUID().uuidString).\(resolvedExt)"
            let fileURL = imagesDir.appendingPathComponent(filename, isDirectory: false)
            try imageData.write(to: fileURL, options: .atomic)

            let label = width > 0 && height > 0 ? "Image (\(width) × \(height))" : "Copied Image"

            do {
                return try self.inTransactionLocked(on: connection) {
                    try self.insertRowLocked(
                        on: connection,
                        kind: .image,
                        content: label,
                        imageFilename: filename,
                        imageWidth: width,
                        imageHeight: height,
                        isPinned: false,
                        createdAt: createdAt,
                        source: source,
                        deviceName: deviceName,
                        contentHash: contentHash
                    )
                }
            } catch {
                try? FileManager.default.removeItem(at: fileURL)
                throw error
            }
        }
    }

    /// Convenience wrapper preserving the existing PNG-focused call signature.
    func insertImageEntry(
        pngData: Data,
        width: Int,
        height: Int,
        createdAt: Date = Date()
    ) async throws -> ClipboardEntry {
        try await insertImageEntry(
            imageData: pngData,
            fileExtension: "png",
            width: width,
            height: height,
            createdAt: createdAt
        )
    }

    /// Returns `true` if an entry with `contentHash` already exists (for idempotent remote sync).
    func entryExists(withContentHash contentHash: String) async throws -> Bool {
        try await performOnQueue {
            try self.openIfNeededLocked()
            guard let connection = self.db else {
                throw DatabaseError.databaseNotOpen
            }
            let sql = "SELECT 1 FROM clipboard_entries WHERE content_hash = ? LIMIT 1;"
            var statement: OpaquePointer?
            let prepareResult = sqlite3_prepare_v2(connection, sql, -1, &statement, nil)
            guard prepareResult == SQLITE_OK, let statement else {
                throw DatabaseError.prepareFailed(
                    code: prepareResult,
                    message: self.lastErrorMessage(on: connection)
                )
            }
            defer { sqlite3_finalize(statement) }
            try self.bindText(contentHash, index: 1, on: statement, connection: connection)
            return sqlite3_step(statement) == SQLITE_ROW
        }
    }

    /// Fetches entries ordered with pinned items first, then descending by timestamp.
    func fetchEntries(matching query: String? = nil) async throws -> [ClipboardEntry] {
        try await performOnQueue {
            try self.openIfNeededLocked()
            return try self.fetchEntriesLocked(matching: query)
        }
    }

    /// Updates an entry's timestamp so it moves to the top of its section (pinned or unpinned).
    func touchEntry(id: Int64, createdAt: Date = Date()) async throws {
        try await performOnQueue {
            try self.openIfNeededLocked()
            guard let connection = self.db else {
                throw DatabaseError.databaseNotOpen
            }

            try self.inTransactionLocked(on: connection) {
                let sql = "UPDATE clipboard_entries SET created_at = ? WHERE id = ?;"
                var statement: OpaquePointer?
                let prepareResult = sqlite3_prepare_v2(connection, sql, -1, &statement, nil)
                guard prepareResult == SQLITE_OK, let statement else {
                    throw DatabaseError.prepareFailed(
                        code: prepareResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }
                defer { sqlite3_finalize(statement) }

                let bindDateResult = sqlite3_bind_double(statement, 1, createdAt.timeIntervalSince1970)
                guard bindDateResult == SQLITE_OK else {
                    throw DatabaseError.executionFailed(
                        code: bindDateResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }

                let bindIDResult = sqlite3_bind_int64(statement, 2, id)
                guard bindIDResult == SQLITE_OK else {
                    throw DatabaseError.executionFailed(
                        code: bindIDResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }

                let stepResult = sqlite3_step(statement)
                guard stepResult == SQLITE_DONE else {
                    throw DatabaseError.executionFailed(
                        code: stepResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }
            }
        }
    }

    /// Persists the pinned/starred state of an entry.
    func setPinned(id: Int64, isPinned: Bool) async throws {
        try await performOnQueue {
            try self.openIfNeededLocked()
            guard let connection = self.db else {
                throw DatabaseError.databaseNotOpen
            }

            try self.inTransactionLocked(on: connection) {
                let sql = "UPDATE clipboard_entries SET is_pinned = ? WHERE id = ?;"
                var statement: OpaquePointer?
                let prepareResult = sqlite3_prepare_v2(connection, sql, -1, &statement, nil)
                guard prepareResult == SQLITE_OK, let statement else {
                    throw DatabaseError.prepareFailed(
                        code: prepareResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }
                defer { sqlite3_finalize(statement) }

                let bindPinResult = sqlite3_bind_int(statement, 1, isPinned ? 1 : 0)
                guard bindPinResult == SQLITE_OK else {
                    throw DatabaseError.executionFailed(
                        code: bindPinResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }

                let bindIDResult = sqlite3_bind_int64(statement, 2, id)
                guard bindIDResult == SQLITE_OK else {
                    throw DatabaseError.executionFailed(
                        code: bindIDResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }

                let stepResult = sqlite3_step(statement)
                guard stepResult == SQLITE_DONE else {
                    throw DatabaseError.executionFailed(
                        code: stepResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }
            }
        }
    }

    /// Deletes a single entry from SQLite and removes any associated image file.
    func deleteEntry(id: Int64) async throws {
        try await performOnQueue {
            try self.openIfNeededLocked()
            guard let connection = self.db else {
                throw DatabaseError.databaseNotOpen
            }

            let imageFilename = try self.inTransactionLocked(on: connection) { () -> String? in
                let filename = try self.imageFilenameLocked(forID: id, on: connection)

                let sql = "DELETE FROM clipboard_entries WHERE id = ?;"
                var statement: OpaquePointer?
                let prepareResult = sqlite3_prepare_v2(connection, sql, -1, &statement, nil)
                guard prepareResult == SQLITE_OK, let statement else {
                    throw DatabaseError.prepareFailed(
                        code: prepareResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }
                defer { sqlite3_finalize(statement) }

                let bindIDResult = sqlite3_bind_int64(statement, 1, id)
                guard bindIDResult == SQLITE_OK else {
                    throw DatabaseError.executionFailed(
                        code: bindIDResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }

                let stepResult = sqlite3_step(statement)
                guard stepResult == SQLITE_DONE else {
                    throw DatabaseError.executionFailed(
                        code: stepResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }

                return filename
            }

            if let imageFilename {
                self.removeImageFiles(named: [imageFilename])
            }
        }
    }

    /// Returns the resolved file URL for the SQLite database (creating its directory if needed).
    func resolvedDatabaseURL() -> URL? {
        try? resolveDatabaseURL()
    }

    /// Returns the on-disk URL for an image entry's stored PNG file, if any.
    func imageURL(for entry: ClipboardEntry) -> URL? {
        guard entry.kind == .image,
              let filename = entry.imageFilename,
              let imagesDir = try? resolveImagesDirectoryURL() else {
            return nil
        }
        return imagesDir.appendingPathComponent(filename, isDirectory: false)
    }

    /// Returns the current on-disk size (in bytes) of the SQLite files and stored image assets.
    func fetchStorageSizeBytes() async throws -> Int64 {
        try await performOnQueue {
            try self.openIfNeededLocked()
            return self.currentStorageBytesLocked()
        }
    }

    /// Deletes all entries whose `created_at` falls within `[startDate, endDate]` inclusive,
    /// cleans up associated image files, and reclaims disk space.
    func deleteEntries(from startDate: Date, to endDate: Date) async throws -> Int {
        try await performOnQueue {
            try self.openIfNeededLocked()
            guard let connection = self.db else {
                throw DatabaseError.databaseNotOpen
            }

            let lower = min(startDate.timeIntervalSince1970, endDate.timeIntervalSince1970)
            let upper = max(startDate.timeIntervalSince1970, endDate.timeIntervalSince1970)

            let result = try self.inTransactionLocked(on: connection) { () -> (count: Int, filenames: [String]) in
                let filenames = try self.imageFilenamesLocked(from: lower, to: upper, on: connection)

                let sql = "DELETE FROM clipboard_entries WHERE created_at >= ? AND created_at <= ?;"
                var statement: OpaquePointer?
                let prepareResult = sqlite3_prepare_v2(connection, sql, -1, &statement, nil)
                guard prepareResult == SQLITE_OK, let statement else {
                    throw DatabaseError.prepareFailed(
                        code: prepareResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }
                defer { sqlite3_finalize(statement) }

                let bindStartResult = sqlite3_bind_double(statement, 1, lower)
                guard bindStartResult == SQLITE_OK else {
                    throw DatabaseError.executionFailed(
                        code: bindStartResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }

                let bindEndResult = sqlite3_bind_double(statement, 2, upper)
                guard bindEndResult == SQLITE_OK else {
                    throw DatabaseError.executionFailed(
                        code: bindEndResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }

                let stepResult = sqlite3_step(statement)
                guard stepResult == SQLITE_DONE else {
                    throw DatabaseError.executionFailed(
                        code: stepResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }

                return (Int(sqlite3_changes(connection)), filenames)
            }

            self.removeImageFiles(named: result.filenames)

            if result.count > 0 {
                try self.reclaimDiskSpaceLocked(on: connection)
            }

            return result.count
        }
    }

    /// Deletes every entry from `clipboard_entries`, removes stored image files, and reclaims storage.
    func clearAllEntries() async throws {
        try await performOnQueue {
            try self.openIfNeededLocked()
            guard let connection = self.db else {
                throw DatabaseError.databaseNotOpen
            }

            try self.inTransactionLocked(on: connection) {
                try self.executeSQL("DELETE FROM clipboard_entries;", on: connection)
            }

            self.removeAllImageFiles()
            try self.reclaimDiskSpaceLocked(on: connection)
        }
    }

    /// Checkpoints WAL and closes the SQLite connection synchronously on shutdown.
    func closeSynchronously() {
        queue.sync {
            closeLocked()
        }
    }

    // MARK: - Private Queue-Isolated Helpers

    private func performOnQueue<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let result = try work()
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func resolveDatabaseURL() throws -> URL {
        if let databaseURL {
            let parentDirectory = databaseURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: parentDirectory, withIntermediateDirectories: true)
            return databaseURL
        }

        guard let appSupportURL = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            throw DatabaseError.applicationSupportUnavailable
        }

        let directoryURL = appSupportURL.appendingPathComponent("ClipVault", isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        return directoryURL.appendingPathComponent("clipboard.sqlite", isDirectory: false)
    }

    private func resolveImagesDirectoryURL() throws -> URL {
        let dbURL = try resolveDatabaseURL()
        let imagesURL = dbURL.deletingLastPathComponent().appendingPathComponent("images", isDirectory: true)
        try FileManager.default.createDirectory(at: imagesURL, withIntermediateDirectories: true)
        return imagesURL
    }

    private func openIfNeededLocked() throws {
        if db != nil {
            return
        }

        let url = try resolveDatabaseURL()
        var connection: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let result = sqlite3_open_v2(url.path, &connection, flags, nil)
        guard result == SQLITE_OK, let connection else {
            let message = connection.map { String(cString: sqlite3_errmsg($0)) } ?? "Unable to open database."
            if let connection {
                sqlite3_close_v2(connection)
            }
            throw DatabaseError.openFailed(code: result, message: message)
        }

        do {
            try executeSQL("PRAGMA journal_mode = WAL;", on: connection)
            try executeSQL("PRAGMA synchronous = NORMAL;", on: connection)
            try executeSQL("PRAGMA busy_timeout = 5000;", on: connection)

            try inTransactionLocked(on: connection) {
                try executeSQL(
                    """
                    CREATE TABLE IF NOT EXISTS clipboard_entries (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        kind TEXT NOT NULL DEFAULT 'text',
                        content TEXT NOT NULL,
                        image_filename TEXT,
                        image_width INTEGER,
                        image_height INTEGER,
                        is_pinned INTEGER NOT NULL DEFAULT 0,
                        created_at REAL NOT NULL,
                        source TEXT NOT NULL DEFAULT 'local',
                        device_name TEXT,
                        content_hash TEXT
                    );
                    """,
                    on: connection
                )

                try migrateSchemaIfNeededLocked(on: connection)

                try executeSQL(
                    """
                    CREATE INDEX IF NOT EXISTS idx_clipboard_entries_sort
                        ON clipboard_entries (is_pinned DESC, created_at DESC, id DESC);
                    """,
                    on: connection
                )

                try executeSQL(
                    """
                    CREATE INDEX IF NOT EXISTS idx_clipboard_entries_hash
                        ON clipboard_entries (content_hash);
                    """,
                    on: connection
                )
            }

            self.db = connection
        } catch {
            sqlite3_close_v2(connection)
            throw error
        }
    }

    private func migrateSchemaIfNeededLocked(on connection: OpaquePointer) throws {
        let existingColumns = try tableColumnsLocked(on: connection)

        let migrations: [(column: String, sql: String)] = [
            ("kind", "ALTER TABLE clipboard_entries ADD COLUMN kind TEXT NOT NULL DEFAULT 'text';"),
            ("image_filename", "ALTER TABLE clipboard_entries ADD COLUMN image_filename TEXT;"),
            ("image_width", "ALTER TABLE clipboard_entries ADD COLUMN image_width INTEGER;"),
            ("image_height", "ALTER TABLE clipboard_entries ADD COLUMN image_height INTEGER;"),
            ("is_pinned", "ALTER TABLE clipboard_entries ADD COLUMN is_pinned INTEGER NOT NULL DEFAULT 0;"),
            ("source", "ALTER TABLE clipboard_entries ADD COLUMN source TEXT NOT NULL DEFAULT 'local';"),
            ("device_name", "ALTER TABLE clipboard_entries ADD COLUMN device_name TEXT;"),
            ("content_hash", "ALTER TABLE clipboard_entries ADD COLUMN content_hash TEXT;"),
        ]

        for migration in migrations where !existingColumns.contains(migration.column) {
            try executeSQL(migration.sql, on: connection)
        }
    }

    private func tableColumnsLocked(on connection: OpaquePointer) throws -> Set<String> {
        var statement: OpaquePointer?
        let sql = "PRAGMA table_info(clipboard_entries);"
        let prepareResult = sqlite3_prepare_v2(connection, sql, -1, &statement, nil)
        guard prepareResult == SQLITE_OK, let statement else {
            throw DatabaseError.prepareFailed(
                code: prepareResult,
                message: lastErrorMessage(on: connection)
            )
        }
        defer { sqlite3_finalize(statement) }

        var columns: Set<String> = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let namePointer = sqlite3_column_text(statement, 1) {
                columns.insert(String(cString: namePointer))
            }
        }
        return columns
    }

    private func insertRowLocked(
        on connection: OpaquePointer,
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
    ) throws -> ClipboardEntry {
        let sql = """
            INSERT INTO clipboard_entries (
                kind, content, image_filename, image_width, image_height,
                is_pinned, created_at, source, device_name, content_hash
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
        var statement: OpaquePointer?
        let prepareResult = sqlite3_prepare_v2(connection, sql, -1, &statement, nil)
        guard prepareResult == SQLITE_OK, let statement else {
            throw DatabaseError.prepareFailed(
                code: prepareResult,
                message: lastErrorMessage(on: connection)
            )
        }
        defer { sqlite3_finalize(statement) }

        try bindText(kind.rawValue, index: 1, on: statement, connection: connection)
        try bindText(content, index: 2, on: statement, connection: connection)

        if let imageFilename {
            try bindText(imageFilename, index: 3, on: statement, connection: connection)
        } else {
            sqlite3_bind_null(statement, 3)
        }

        if let imageWidth {
            sqlite3_bind_int(statement, 4, Int32(imageWidth))
        } else {
            sqlite3_bind_null(statement, 4)
        }

        if let imageHeight {
            sqlite3_bind_int(statement, 5, Int32(imageHeight))
        } else {
            sqlite3_bind_null(statement, 5)
        }

        sqlite3_bind_int(statement, 6, isPinned ? 1 : 0)
        sqlite3_bind_double(statement, 7, createdAt.timeIntervalSince1970)
        try bindText(source.rawValue, index: 8, on: statement, connection: connection)

        if let deviceName {
            try bindText(deviceName, index: 9, on: statement, connection: connection)
        } else {
            sqlite3_bind_null(statement, 9)
        }

        if let contentHash {
            try bindText(contentHash, index: 10, on: statement, connection: connection)
        } else {
            sqlite3_bind_null(statement, 10)
        }

        let stepResult = sqlite3_step(statement)
        guard stepResult == SQLITE_DONE else {
            throw DatabaseError.executionFailed(
                code: stepResult,
                message: lastErrorMessage(on: connection)
            )
        }

        let rowID = sqlite3_last_insert_rowid(connection)
        return ClipboardEntry(
            id: rowID,
            kind: kind,
            content: content,
            imageFilename: imageFilename,
            imageWidth: imageWidth,
            imageHeight: imageHeight,
            isPinned: isPinned,
            createdAt: createdAt,
            source: source,
            deviceName: deviceName,
            contentHash: contentHash
        )
    }

    private func fetchEntriesLocked(matching query: String?) throws -> [ClipboardEntry] {
        guard let connection = db else {
            throw DatabaseError.databaseNotOpen
        }

        let trimmedQuery = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let sql: String
        if trimmedQuery.isEmpty {
            sql = """
                SELECT id, kind, content, image_filename, image_width, image_height,
                       is_pinned, created_at, source, device_name, content_hash
                FROM clipboard_entries
                ORDER BY is_pinned DESC, created_at DESC, id DESC;
                """
        } else {
            sql = """
                SELECT id, kind, content, image_filename, image_width, image_height,
                       is_pinned, created_at, source, device_name, content_hash
                FROM clipboard_entries
                WHERE content LIKE ? ESCAPE '\\'
                ORDER BY is_pinned DESC, created_at DESC, id DESC;
                """
        }

        var statement: OpaquePointer?
        let prepareResult = sqlite3_prepare_v2(connection, sql, -1, &statement, nil)
        guard prepareResult == SQLITE_OK, let statement else {
            throw DatabaseError.prepareFailed(
                code: prepareResult,
                message: lastErrorMessage(on: connection)
            )
        }
        defer { sqlite3_finalize(statement) }

        if !trimmedQuery.isEmpty {
            let escaped = escapeLikePattern(trimmedQuery)
            let pattern = "%\(escaped)%"
            try bindText(pattern, index: 1, on: statement, connection: connection)
        }

        var entries: [ClipboardEntry] = []
        while true {
            let stepResult = sqlite3_step(statement)
            if stepResult == SQLITE_ROW {
                let id = sqlite3_column_int64(statement, 0)
                let kindRaw = sqlite3_column_text(statement, 1).map { String(cString: $0) } ?? "text"
                let kind = ClipboardEntryKind(rawValue: kindRaw) ?? .text
                guard let contentPointer = sqlite3_column_text(statement, 2) else {
                    continue
                }
                let content = String(cString: contentPointer)
                let imageFilename = sqlite3_column_text(statement, 3).map { String(cString: $0) }
                let imageWidth = sqlite3_column_type(statement, 4) != SQLITE_NULL
                    ? Int(sqlite3_column_int(statement, 4))
                    : nil
                let imageHeight = sqlite3_column_type(statement, 5) != SQLITE_NULL
                    ? Int(sqlite3_column_int(statement, 5))
                    : nil
                let isPinned = sqlite3_column_int(statement, 6) != 0
                let timestamp = sqlite3_column_double(statement, 7)
                let sourceRaw = sqlite3_column_text(statement, 8).map { String(cString: $0) } ?? "local"
                let source = ClipboardEntrySource(rawValue: sourceRaw) ?? .local
                let deviceName = sqlite3_column_text(statement, 9).map { String(cString: $0) }
                let contentHash = sqlite3_column_text(statement, 10).map { String(cString: $0) }

                entries.append(
                    ClipboardEntry(
                        id: id,
                        kind: kind,
                        content: content,
                        imageFilename: imageFilename,
                        imageWidth: imageWidth,
                        imageHeight: imageHeight,
                        isPinned: isPinned,
                        createdAt: Date(timeIntervalSince1970: timestamp),
                        source: source,
                        deviceName: deviceName,
                        contentHash: contentHash
                    )
                )
            } else if stepResult == SQLITE_DONE {
                break
            } else {
                throw DatabaseError.executionFailed(
                    code: stepResult,
                    message: lastErrorMessage(on: connection)
                )
            }
        }

        return entries
    }

    private func imageFilenameLocked(forID id: Int64, on connection: OpaquePointer) throws -> String? {
        let sql = "SELECT image_filename FROM clipboard_entries WHERE id = ? LIMIT 1;"
        var statement: OpaquePointer?
        let prepareResult = sqlite3_prepare_v2(connection, sql, -1, &statement, nil)
        guard prepareResult == SQLITE_OK, let statement else {
            throw DatabaseError.prepareFailed(
                code: prepareResult,
                message: lastErrorMessage(on: connection)
            )
        }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_int64(statement, 1, id)
        if sqlite3_step(statement) == SQLITE_ROW,
           let pointer = sqlite3_column_text(statement, 0) {
            return String(cString: pointer)
        }
        return nil
    }

    private func imageFilenamesLocked(from lower: Double, to upper: Double, on connection: OpaquePointer) throws -> [String] {
        let sql = """
            SELECT image_filename
            FROM clipboard_entries
            WHERE created_at >= ? AND created_at <= ? AND image_filename IS NOT NULL;
            """
        var statement: OpaquePointer?
        let prepareResult = sqlite3_prepare_v2(connection, sql, -1, &statement, nil)
        guard prepareResult == SQLITE_OK, let statement else {
            throw DatabaseError.prepareFailed(
                code: prepareResult,
                message: lastErrorMessage(on: connection)
            )
        }
        defer { sqlite3_finalize(statement) }

        sqlite3_bind_double(statement, 1, lower)
        sqlite3_bind_double(statement, 2, upper)

        var filenames: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let pointer = sqlite3_column_text(statement, 0) {
                filenames.append(String(cString: pointer))
            }
        }
        return filenames
    }

    private func removeImageFiles(named filenames: [String]) {
        guard !filenames.isEmpty, let imagesDir = try? resolveImagesDirectoryURL() else { return }
        for filename in filenames {
            let fileURL = imagesDir.appendingPathComponent(filename, isDirectory: false)
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    private func removeAllImageFiles() {
        guard let imagesDir = try? resolveImagesDirectoryURL(),
              let files = try? FileManager.default.contentsOfDirectory(at: imagesDir, includingPropertiesForKeys: nil) else {
            return
        }
        for fileURL in files {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    private func bindText(
        _ value: String,
        index: Int32,
        on statement: OpaquePointer,
        connection: OpaquePointer
    ) throws {
        let result = sqlite3_bind_text(statement, index, value, -1, Self.sqliteTransient)
        guard result == SQLITE_OK else {
            throw DatabaseError.executionFailed(
                code: result,
                message: lastErrorMessage(on: connection)
            )
        }
    }

    private func inTransactionLocked<T>(on connection: OpaquePointer, _ body: () throws -> T) throws -> T {
        try executeSQL("BEGIN IMMEDIATE TRANSACTION;", on: connection)
        do {
            let value = try body()
            try executeSQL("COMMIT;", on: connection)
            return value
        } catch {
            _ = sqlite3_exec(connection, "ROLLBACK;", nil, nil, nil)
            throw error
        }
    }

    private func executeSQL(_ sql: String, on connection: OpaquePointer) throws {
        var errorMessagePointer: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(connection, sql, nil, nil, &errorMessagePointer)
        if result != SQLITE_OK {
            let message: String
            if let errorMessagePointer {
                message = String(cString: errorMessagePointer)
                sqlite3_free(errorMessagePointer)
            } else {
                message = lastErrorMessage(on: connection)
            }
            throw DatabaseError.executionFailed(code: result, message: message)
        }
    }

    private func escapeLikePattern(_ query: String) -> String {
        query
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_")
    }

    private func lastErrorMessage(on connection: OpaquePointer) -> String {
        String(cString: sqlite3_errmsg(connection))
    }

    private func reclaimDiskSpaceLocked(on connection: OpaquePointer) throws {
        try executeSQL("VACUUM;", on: connection)
        _ = sqlite3_wal_checkpoint_v2(connection, nil, SQLITE_CHECKPOINT_TRUNCATE, nil, nil)
    }

    private func currentStorageBytesLocked() -> Int64 {
        guard let baseURL = try? resolveDatabaseURL() else {
            return 0
        }

        let dbPaths = [
            baseURL.path,
            baseURL.path + "-wal",
            baseURL.path + "-shm",
        ]

        var totalBytes: Int64 = 0
        for path in dbPaths {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
                  let fileSize = attributes[.size] as? NSNumber else {
                continue
            }
            totalBytes += fileSize.int64Value
        }

        if let imagesDir = try? resolveImagesDirectoryURL(),
           let imageFiles = try? FileManager.default.contentsOfDirectory(
               at: imagesDir,
               includingPropertiesForKeys: [.fileSizeKey],
               options: [.skipsHiddenFiles]
           ) {
            for fileURL in imageFiles {
                if let fileSize = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    totalBytes += Int64(fileSize)
                }
            }
        }

        return totalBytes
    }

    private func closeLocked() {
        guard let connection = db else { return }
        _ = sqlite3_wal_checkpoint_v2(connection, nil, SQLITE_CHECKPOINT_TRUNCATE, nil, nil)
        sqlite3_close_v2(connection)
        db = nil
    }
}
