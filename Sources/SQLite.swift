import Foundation
import SQLite3

enum DatabaseError: LocalizedError {
    case sqlite(Int32)
    case invalidArchive
    case newerArchive
    case missingEntry
    case protectedLocation
    case alreadyOpen
    case file(Int32)

    var errorDescription: String? {
        switch self {
        case .sqlite(let code): return L10n.format("format.sqlite", code)
        case .invalidArchive: return L10n.text("error.invalidBackup")
        case .newerArchive: return L10n.text("error.newerBackup")
        case .missingEntry: return L10n.text("error.missingNote")
        case .protectedLocation: return L10n.text("error.destination")
        case .alreadyOpen: return L10n.text("error.alreadyOpen")
        case .file(let code): return L10n.format("format.filesystem", code)
        }
    }
}

final class SQLiteDatabase {
    let handle: OpaquePointer

    init(url: URL, flags: Int32) throws {
        var pointer: OpaquePointer?
        let result = sqlite3_open_v2(url.path, &pointer, flags, nil)
        guard result == SQLITE_OK, let pointer else {
            sqlite3_close(pointer)
            throw DatabaseError.sqlite(result)
        }
        handle = pointer
        sqlite3_busy_timeout(handle, 1_000)
        try run("PRAGMA trusted_schema = OFF")
    }

    deinit { sqlite3_close_v2(handle) }

    func run(_ sql: String) throws {
        let result = sqlite3_exec(handle, sql, nil, nil, nil)
        guard result == SQLITE_OK else { throw DatabaseError.sqlite(result) }
    }

    func prepare(_ sql: String) throws -> SQLiteStatement {
        var pointer: OpaquePointer?
        let result = sqlite3_prepare_v2(handle, sql, -1, &pointer, nil)
        guard result == SQLITE_OK, let pointer else { throw DatabaseError.sqlite(result) }
        return SQLiteStatement(pointer)
    }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        try run("BEGIN IMMEDIATE")
        do {
            let result = try body()
            try run("COMMIT")
            return result
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }

    func integer(_ sql: String) throws -> Int64 {
        let query = try prepare(sql)
        guard try query.next() else { throw DatabaseError.invalidArchive }
        return query.integer(0)
    }

    func text(_ sql: String) throws -> String {
        let query = try prepare(sql)
        guard try query.next() else { throw DatabaseError.invalidArchive }
        return query.text(0)
    }

    func copy(to target: SQLiteDatabase) throws {
        guard let backup = sqlite3_backup_init(target.handle, "main", handle, "main") else {
            throw DatabaseError.sqlite(sqlite3_errcode(target.handle))
        }
        let step = sqlite3_backup_step(backup, -1)
        let finish = sqlite3_backup_finish(backup)
        guard step == SQLITE_DONE else { throw DatabaseError.sqlite(step) }
        guard finish == SQLITE_OK else { throw DatabaseError.sqlite(finish) }
    }

    func installSearchFunction() throws {
        let result = sqlite3_create_function_v2(
            handle, "contains_text", 2, SQLITE_UTF8 | SQLITE_DETERMINISTIC, nil,
            { context, _, values in
                guard let values,
                      let source = sqlite3_value_text(values[0]),
                      let query = sqlite3_value_text(values[1]) else {
                    sqlite3_result_int(context, 0)
                    return
                }
                let text = decodeText(source, count: sqlite3_value_bytes(values[0]))
                let fragment = decodeText(query, count: sqlite3_value_bytes(values[1]))
                let contains = text.range(of: fragment, options: .caseInsensitive) != nil
                sqlite3_result_int(context, contains ? 1 : 0)
            }, nil, nil, nil
        )
        guard result == SQLITE_OK else { throw DatabaseError.sqlite(result) }
    }
}

final class SQLiteStatement {
    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private let handle: OpaquePointer

    init(_ handle: OpaquePointer) { self.handle = handle }
    deinit { sqlite3_finalize(handle) }

    func bind(_ text: String, at index: Int32) throws {
        let length = Int32(exactly: text.utf8.count)
        guard let length else { throw DatabaseError.sqlite(SQLITE_TOOBIG) }
        let result = text.withCString {
            sqlite3_bind_text(handle, index, $0, length, Self.transient)
        }
        guard result == SQLITE_OK else { throw DatabaseError.sqlite(result) }
    }

    func bind(_ integer: Int64, at index: Int32) throws {
        let result = sqlite3_bind_int64(handle, index, integer)
        guard result == SQLITE_OK else { throw DatabaseError.sqlite(result) }
    }

    func bind(_ number: Double, at index: Int32) throws {
        let result = sqlite3_bind_double(handle, index, number)
        guard result == SQLITE_OK else { throw DatabaseError.sqlite(result) }
    }

    func next() throws -> Bool {
        let result = sqlite3_step(handle)
        switch result {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default: throw DatabaseError.sqlite(result)
        }
    }

    func execute() throws { _ = try next() }

    func integer(_ index: Int32) -> Int64 { sqlite3_column_int64(handle, index) }
    func double(_ index: Int32) -> Double { sqlite3_column_double(handle, index) }

    func text(_ index: Int32) -> String {
        guard let bytes = sqlite3_column_text(handle, index) else { return "" }
        return decodeText(bytes, count: sqlite3_column_bytes(handle, index))
    }
}

private func decodeText(_ bytes: UnsafePointer<UInt8>, count: Int32) -> String {
    String(decoding: UnsafeBufferPointer(start: bytes, count: Int(count)), as: UTF8.self)
}
