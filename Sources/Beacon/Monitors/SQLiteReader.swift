import Foundation
import SQLite3

/// Lightweight, strictly read-only SQLite3 wrapper.
/// Never writes to, checkpoints, or mutates source databases owned by Codex or Antigravity.
/// Distinguishes clean query completion (`SQLITE_DONE`) from transient lock/busy/IO errors
/// so callers never mistake a contended read for an empty result set.
final class SQLiteReader {
    private var db: OpaquePointer?
    private let path: String

    init?(path: String) {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        self.path = path
        guard let opened = Self.openConnection(path: path, immutable: false)
                ?? (!FileManager.default.fileExists(atPath: path + "-wal")
                    ? Self.openConnection(path: path, immutable: true)
                    : nil) else {
            return nil
        }
        self.db = opened
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    private static func openConnection(path: String, immutable: Bool) -> OpaquePointer? {
        let uri = makeReadOnlyURI(path: path, immutable: immutable)
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX
        if sqlite3_open_v2(uri, &handle, flags, nil) == SQLITE_OK, let opened = handle {
            sqlite3_busy_timeout(opened, 350)
            return opened
        }
        if let h = handle {
            sqlite3_close(h)
        }
        return nil
    }

    private static func makeReadOnlyURI(path: String, immutable: Bool) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "?#")
        let encoded = path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path
        return immutable ? "file:\(encoded)?mode=ro&immutable=1" : "file:\(encoded)?mode=ro"
    }

    /// Executes `sql` and invokes `rowHandler` for every row.
    /// Returns `true` ONLY when preparation succeeded and stepping completed cleanly with `SQLITE_DONE`.
    /// Returns `false` if the DB was momentarily busy, locked, or hit a WAL checkpoint race.
    @discardableResult
    func query(_ sql: String, _ rowHandler: (OpaquePointer) -> Void) -> Bool {
        if runQuery(on: db, sql: sql, rowHandler: rowHandler) {
            return true
        }

        // If WAL mode had no `-shm`/`-wal` sidecar when opened read-only, `prepare` can return SQLITE_CANTOPEN.
        // Retry once with `immutable=1` ONLY when no active `-wal` file exists (guaranteeing no stale reads).
        let walPath = path + "-wal"
        if !FileManager.default.fileExists(atPath: walPath),
           let immDB = Self.openConnection(path: path, immutable: true) {
            defer { sqlite3_close(immDB) }
            return runQuery(on: immDB, sql: sql, rowHandler: rowHandler)
        }

        return false
    }

    private func runQuery(on handle: OpaquePointer?, sql: String, rowHandler: (OpaquePointer) -> Void) -> Bool {
        guard let handle else { return false }
        var stmt: OpaquePointer?
        let prepRC = sqlite3_prepare_v2(handle, sql, -1, &stmt, nil)
        guard prepRC == SQLITE_OK, let statement = stmt else {
            return false
        }
        defer { sqlite3_finalize(statement) }

        while true {
            let rc = sqlite3_step(statement)
            if rc == SQLITE_ROW {
                rowHandler(statement)
            } else if rc == SQLITE_DONE {
                return true
            } else {
                // SQLITE_BUSY, SQLITE_LOCKED, SQLITE_IOERR, etc. -> abort and tell caller to preserve last snapshot
                return false
            }
        }
    }

    static func string(_ stmt: OpaquePointer, col: Int32) -> String? {
        guard sqlite3_column_type(stmt, col) != SQLITE_NULL,
              let cStr = sqlite3_column_text(stmt, col) else {
            return nil
        }
        return String(cString: cStr)
    }

    static func int64(_ stmt: OpaquePointer, col: Int32) -> Int64 {
        sqlite3_column_int64(stmt, col)
    }

    static func double(_ stmt: OpaquePointer, col: Int32) -> Double {
        sqlite3_column_double(stmt, col)
    }
}
