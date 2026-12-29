import Darwin
import SQLite3

/// Guesses whether Clenvra has Full Disk Access, so the Overview can explain why some areas may be skipped.
///
/// macOS offers no API for this; reading a file that only Full Disk Access unlocks is the usual signal.
public enum FullDiskAccess {
    public enum Status: Sendable, Equatable {
        case granted
        case notGranted
        /// The grant cannot be established, for example because macOS blocked the privacy database.
        case unknown
    }

    /// Opening the per-user privacy database tests access without reading any records.
    /// App containers can be readable independently of Full Disk Access.
    public static func probePaths(home: String) -> [String] {
        [home + "/Library/Application Support/com.apple.TCC/TCC.db"]
    }

    /// Readability alone is insufficient on guests with relaxed filesystem protections.
    /// Check only our own bundle's system grant, without loading any other privacy records.
    public static func status(
        home: String, bundleID: String, database: String = "/Library/Application Support/com.apple.TCC/TCC.db"
    ) -> Status {
        let access = probe(paths: probePaths(home: home))
        // A missing user database says nothing about the system-wide grant.
        if access == .notGranted { return .unknown }
        guard !bundleID.isEmpty else { return .unknown }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(database, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            // A denied read is possible even when the Settings switch is on.
            return .unknown
        }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let sql =
            "SELECT auth_value FROM access WHERE service='kTCCServiceSystemPolicyAllFiles' AND client_type=0 AND client=?"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else { return .unknown }
        return bundleID.withCString { client in
            guard sqlite3_bind_text(statement, 1, client, -1, nil) == SQLITE_OK else { return .unknown }
            defer { sqlite3_clear_bindings(statement) }
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return .notGranted
            case SQLITE_ROW: return sqlite3_column_int(statement, 0) == 2 ? .granted : .notGranted
            default: return .unknown
            }
        }
    }

    /// Opens each path read-only (listing folders): any success means granted; a permission error means not granted.
    public static func probe(paths: [String]) -> Status {
        var denied = false
        for path in paths {
            switch check(path) {
            case .granted: return .granted
            case .notGranted: denied = true
            case .unknown: continue
            }
        }
        return denied ? .notGranted : .unknown
    }

    private static func check(_ path: String) -> Status {
        var info = stat()
        if stat(path, &info) != 0 { return status(for: errno) }
        if info.st_mode & S_IFMT == S_IFDIR {
            guard let directory = opendir(path) else { return status(for: errno) }
            closedir(directory)
            return .granted
        }
        let descriptor = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return status(for: errno) }
        close(descriptor)
        return .granted
    }

    private static func status(for error: Int32) -> Status {
        error == EPERM || error == EACCES ? .notGranted : .unknown
    }
}
