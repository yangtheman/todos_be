import Foundation
import SQLite3
import TodoDomain

public struct SQLiteError: Error, CustomStringConvertible {
    public let description: String
}

/// The domain's TodoRepository backed by a SQLite file, using the C API from the system `SQLite3` module.
/// An `actor` owns the connection handle, so only one statement runs on it at a time.
public actor SQLiteTodoRepository: TodoRepository {
    // `nonisolated(unsafe)` lets the nonisolated `deinit` close the handle. That is safe:
    // deinit runs only after every other reference to the actor is gone.
    nonisolated(unsafe) private let db: OpaquePointer

    /// Opens (or creates) the database file and creates the `todos` table from API.md.
    public init(path: String) throws {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &handle, flags, nil) == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "out of memory"
            sqlite3_close(handle)
            throw SQLiteError(description: "open \(path): \(message)")
        }
        db = handle
        sqlite3_busy_timeout(db, 5000)
        let schema = """
            CREATE TABLE IF NOT EXISTS todos (
              id          INTEGER PRIMARY KEY AUTOINCREMENT,
              title       TEXT    NOT NULL,
              description TEXT    NOT NULL DEFAULT '',
              completed   INTEGER NOT NULL DEFAULT 0,
              created_at  TEXT    NOT NULL,
              updated_at  TEXT    NOT NULL
            )
            """
        guard sqlite3_exec(db, schema, nil, nil, nil) == SQLITE_OK else {
            let error = SQLiteError(description: String(cString: sqlite3_errmsg(db)))
            sqlite3_close(db)
            throw error
        }
    }

    deinit { sqlite3_close(db) }

    /// Reserves the next id by bumping AUTOINCREMENT's own counter in `sqlite_sequence`.
    /// The counter only grows, so ids are never reused, even if the reserved id is never saved.
    public func nextId() throws -> TodoId {
        try exec("BEGIN IMMEDIATE")
        do {
            try exec("""
                INSERT INTO sqlite_sequence (name, seq)
                SELECT 'todos', 0 WHERE NOT EXISTS (SELECT 1 FROM sqlite_sequence WHERE name = 'todos')
                """)
            let id = try query("UPDATE sqlite_sequence SET seq = seq + 1 WHERE name = 'todos' RETURNING seq") {
                Int(sqlite3_column_int64($0, 0))
            }.first
            try exec("COMMIT")
            guard let id else { throw SQLiteError(description: "sqlite_sequence has no row for todos") }
            return try TodoId(id)
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    public func findById(_ id: TodoId) throws -> Todo? {
        try query("SELECT \(Self.columns) FROM todos WHERE id = ?", [.int(id.value)], row: Self.todo).first
    }

    public func findAll() throws -> [Todo] {
        try query("SELECT \(Self.columns) FROM todos ORDER BY id", row: Self.todo)
    }

    public func save(_ todo: Todo) throws {
        try run("""
            INSERT INTO todos (id, title, description, completed, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT (id) DO UPDATE SET
              title = excluded.title, description = excluded.description, completed = excluded.completed,
              created_at = excluded.created_at, updated_at = excluded.updated_at
            """, [.int(todo.id.value), .text(todo.title.value), .text(todo.description.value),
                  .int(todo.isCompleted ? 1 : 0),
                  .text(Self.timestamp(todo.createdAt)), .text(Self.timestamp(todo.updatedAt))])
    }

    public func delete(_ id: TodoId) throws {
        try run("DELETE FROM todos WHERE id = ?", [.int(id.value)])
    }

    // MARK: - Row mapping

    private static let columns = "id, title, description, completed, created_at, updated_at"

    /// Maps one row to the aggregate. Each column goes through its value object, so a
    /// bad row fails here instead of producing an invalid Todo.
    private static func todo(_ stmt: OpaquePointer) throws -> Todo {
        Todo.reconstitute(id: try TodoId(Int(sqlite3_column_int64(stmt, 0))),
                          title: try Title(text(stmt, 1)),
                          description: try Description(text(stmt, 2)),
                          isCompleted: sqlite3_column_int64(stmt, 3) != 0,
                          createdAt: try date(text(stmt, 4)),
                          updatedAt: try date(text(stmt, 5)))
    }

    private static func text(_ stmt: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(stmt, column).map { String(cString: $0) } ?? ""
    }

    /// RFC 3339 in UTC, second precision, e.g. 2026-11-26T10:00:00Z.
    private static func timestamp(_ date: Date) -> String { date.formatted(.iso8601) }

    private static func date(_ text: String) throws -> Date {
        do { return try Date(text, strategy: .iso8601) } catch {
            throw SQLiteError(description: "bad timestamp in database: \(text)")
        }
    }

    // MARK: - Statement helpers

    private enum Value {
        case int(Int)
        case text(String)
    }

    private func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw lastError() }
    }

    private func run(_ sql: String, _ values: [Value] = []) throws {
        _ = try query(sql, values) { _ in () }
    }

    /// Prepares, binds, and steps a statement, mapping each result row with `row`.
    private func query<T>(_ sql: String, _ values: [Value] = [],
                          row: (OpaquePointer) throws -> T) throws -> [T] {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { throw lastError() }
        // `defer` runs when the scope exits by any path, including a throw, so the statement is always freed.
        defer { sqlite3_finalize(stmt) }

        // SQLITE_TRANSIENT tells SQLite to copy the string, since Swift may free it after the call.
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (index, value) in values.enumerated() {
            let position = Int32(index + 1)
            switch value {
            case .int(let n): sqlite3_bind_int64(stmt, position, Int64(n))
            case .text(let s): sqlite3_bind_text(stmt, position, s, -1, transient)
            }
        }

        var rows: [T] = []
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: rows.append(try row(stmt))
            case SQLITE_DONE: return rows
            default: throw lastError()
            }
        }
    }

    private func lastError() -> SQLiteError {
        SQLiteError(description: String(cString: sqlite3_errmsg(db)))
    }
}
