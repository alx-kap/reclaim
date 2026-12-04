import Foundation
import SQLite3

/// Minimal SQLite3 wrapper. No third-party dependencies (CLAUDE.md).
public final class SQLiteDatabase {
    public struct Error: Swift.Error, CustomStringConvertible {
        public let message: String
        public var description: String { message }
    }

    private var handle: OpaquePointer?

    /// Opens a database. `readOnly` uses SQLITE_OPEN_READONLY, which is what we always use for chat.db copies.
    public init(path: String, readOnly: Bool) throws {
        let flags = readOnly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        let rc = sqlite3_open_v2(path, &handle, flags | SQLITE_OPEN_NOMUTEX, nil)
        guard rc == SQLITE_OK else {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "code \(rc)"
            sqlite3_close(handle)
            handle = nil
            throw Error(message: "open \(path): \(msg)")
        }
    }

    deinit { sqlite3_close(handle) }

    public func execute(_ sql: String) throws {
        var err: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(handle, sql, nil, nil, &err) == SQLITE_OK else {
            let msg = err.map { String(cString: $0) } ?? "unknown error"
            sqlite3_free(err)
            throw Error(message: msg)
        }
    }

    /// Runs a query and calls `row` for every result row.
    public func query(_ sql: String, _ bindings: [Value] = [], row: (Row) throws -> Void = { _ in }) throws {
        let stmt = try prepare(sql)
        try stmt.run(bindings, row: row)
    }

    /// A prepared statement, for running the same insert many times.
    public func prepare(_ sql: String) throws -> Statement {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw Error(message: "prepare: \(String(cString: sqlite3_errmsg(handle))) — \(sql)")
        }
        return Statement(db: handle, stmt: stmt)
    }

    /// Runs `body` in a transaction; rolls back if it throws.
    public func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try execute("COMMIT")
            return result
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }

    public final class Statement {
        let db: OpaquePointer?
        let stmt: OpaquePointer

        init(db: OpaquePointer?, stmt: OpaquePointer) { self.db = db; self.stmt = stmt }
        deinit { sqlite3_finalize(stmt) }

        public func run(_ bindings: [Value] = [], row: (Row) throws -> Void = { _ in }) throws {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            for (i, value) in bindings.enumerated() {
                let idx = Int32(i + 1)
                switch value {
                case .null: sqlite3_bind_null(stmt, idx)
                case .int(let v): sqlite3_bind_int64(stmt, idx, v)
                case .double(let v): sqlite3_bind_double(stmt, idx, v)
                case .text(let v): sqlite3_bind_text(stmt, idx, v, -1, SQLITE_TRANSIENT)
                case .blob(let v):
                    _ = v.withUnsafeBytes { sqlite3_bind_blob(stmt, idx, $0.baseAddress, Int32(v.count), SQLITE_TRANSIENT) }
                }
            }
            while true {
                let rc = sqlite3_step(stmt)
                if rc == SQLITE_DONE { break }
                guard rc == SQLITE_ROW else {
                    throw Error(message: "step: \(String(cString: sqlite3_errmsg(db)))")
                }
                try row(Row(stmt: stmt))
            }
        }
    }

    /// Column names of a table (PRAGMA table_info), in order.
    public func columns(of table: String) throws -> [String] {
        var names: [String] = []
        try query("PRAGMA table_info(\(table))") { names.append($0.string(1) ?? "") }
        return names
    }

    public enum Value {
        case null, int(Int64), double(Double), text(String), blob(Data)

        public static func optional(_ v: Int64?) -> Value { v.map(Value.int) ?? .null }
        public static func optional(_ v: String?) -> Value { v.map(Value.text) ?? .null }
        public static func optional(_ v: Double?) -> Value { v.map(Value.double) ?? .null }
        public static func bool(_ v: Bool) -> Value { .int(v ? 1 : 0) }
        public static func optional(_ v: Bool?) -> Value { v.map { .int($0 ? 1 : 0) } ?? .null }
    }

    public struct Row {
        let stmt: OpaquePointer
        public func isNull(_ i: Int32) -> Bool { sqlite3_column_type(stmt, i) == SQLITE_NULL }
        public func int(_ i: Int32) -> Int64 { sqlite3_column_int64(stmt, i) }
        public func optionalInt(_ i: Int32) -> Int64? { isNull(i) ? nil : int(i) }
        public func double(_ i: Int32) -> Double { sqlite3_column_double(stmt, i) }
        public func optionalDouble(_ i: Int32) -> Double? { isNull(i) ? nil : double(i) }
        public func bool(_ i: Int32) -> Bool { int(i) != 0 }
        public func optionalBool(_ i: Int32) -> Bool? { isNull(i) ? nil : bool(i) }
        public func data(_ i: Int32) -> Data? {
            guard let p = sqlite3_column_blob(stmt, i) else { return isNull(i) ? nil : Data() }
            return Data(bytes: p, count: Int(sqlite3_column_bytes(stmt, i)))
        }
        public func string(_ i: Int32) -> String? {
            guard let c = sqlite3_column_text(stmt, i) else { return nil }
            return String(cString: c)
        }
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
