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

/// Thread-safe, off-main-thread SQLite persistence manager for clipboard history.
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

    /// Opens the SQLite database (creating directories and schema if needed) and loads persisted entries.
    func initializeAndFetchEntries() async throws -> [ClipboardEntry] {
        try await performOnQueue {
            try self.openIfNeededLocked()
            return try self.fetchEntriesLocked(matching: nil)
        }
    }

    /// Inserts a new plain-text clipboard entry inside a transaction and returns the stored model.
    func insertEntry(content: String, createdAt: Date = Date()) async throws -> ClipboardEntry {
        try await performOnQueue {
            try self.openIfNeededLocked()
            guard let connection = self.db else {
                throw DatabaseError.databaseNotOpen
            }

            return try self.inTransactionLocked(on: connection) {
                let sql = "INSERT INTO clipboard_entries (content, created_at) VALUES (?, ?);"
                var statement: OpaquePointer?
                let prepareResult = sqlite3_prepare_v2(connection, sql, -1, &statement, nil)
                guard prepareResult == SQLITE_OK, let statement else {
                    throw DatabaseError.prepareFailed(
                        code: prepareResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }
                defer { sqlite3_finalize(statement) }

                let bindTextResult = sqlite3_bind_text(statement, 1, content, -1, Self.sqliteTransient)
                guard bindTextResult == SQLITE_OK else {
                    throw DatabaseError.executionFailed(
                        code: bindTextResult,
                        message: self.lastErrorMessage(on: connection)
                    )
                }

                let bindDateResult = sqlite3_bind_double(statement, 2, createdAt.timeIntervalSince1970)
                guard bindDateResult == SQLITE_OK else {
                    throw DatabaseError.executionFailed(
                        code: bindDateResult,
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

                let rowID = sqlite3_last_insert_rowid(connection)
                return ClipboardEntry(id: rowID, content: content, createdAt: createdAt)
            }
        }
    }

    /// Fetches entries in descending chronological order, optionally filtered by substring match.
    func fetchEntries(matching query: String? = nil) async throws -> [ClipboardEntry] {
        try await performOnQueue {
            try self.openIfNeededLocked()
            return try self.fetchEntriesLocked(matching: query)
        }
    }

    /// Updates an entry's timestamp so it moves back to the top of descending chronological history.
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

    /// Deletes a single entry from SQLite by its primary key.
    func deleteEntry(id: Int64) async throws {
        try await performOnQueue {
            try self.openIfNeededLocked()
            guard let connection = self.db else {
                throw DatabaseError.databaseNotOpen
            }

            try self.inTransactionLocked(on: connection) {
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
            }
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
                        content TEXT NOT NULL,
                        created_at REAL NOT NULL
                    );
                    """,
                    on: connection
                )
                try executeSQL(
                    """
                    CREATE INDEX IF NOT EXISTS idx_clipboard_entries_created_at
                        ON clipboard_entries (created_at DESC, id DESC);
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

    private func fetchEntriesLocked(matching query: String?) throws -> [ClipboardEntry] {
        guard let connection = db else {
            throw DatabaseError.databaseNotOpen
        }

        let trimmedQuery = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let sql: String
        if trimmedQuery.isEmpty {
            sql = """
                SELECT id, content, created_at
                FROM clipboard_entries
                ORDER BY created_at DESC, id DESC;
                """
        } else {
            sql = """
                SELECT id, content, created_at
                FROM clipboard_entries
                WHERE content LIKE ? ESCAPE '\\'
                ORDER BY created_at DESC, id DESC;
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
            let bindResult = sqlite3_bind_text(statement, 1, pattern, -1, Self.sqliteTransient)
            guard bindResult == SQLITE_OK else {
                throw DatabaseError.executionFailed(
                    code: bindResult,
                    message: lastErrorMessage(on: connection)
                )
            }
        }

        var entries: [ClipboardEntry] = []
        while true {
            let stepResult = sqlite3_step(statement)
            if stepResult == SQLITE_ROW {
                let id = sqlite3_column_int64(statement, 0)
                guard let textPointer = sqlite3_column_text(statement, 1) else {
                    continue
                }
                let content = String(cString: textPointer)
                let timestamp = sqlite3_column_double(statement, 2)
                entries.append(
                    ClipboardEntry(
                        id: id,
                        content: content,
                        createdAt: Date(timeIntervalSince1970: timestamp)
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

    private func closeLocked() {
        guard let connection = db else { return }
        _ = sqlite3_wal_checkpoint_v2(connection, nil, SQLITE_CHECKPOINT_TRUNCATE, nil, nil)
        sqlite3_close_v2(connection)
        db = nil
    }
}
