import Darwin
import Foundation
import SQLite3

struct Entry: Equatable {
    let id: Int64
    let text: String
    let created: Date
}

func hasText(_ text: String) -> Bool {
    !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

final class Archive {
    private static let applicationID: Int64 = 0x4348_524E
    private static let schemaVersion: Int64 = 1
    private static let privateDirectory: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
    private let database: SQLiteDatabase
    private let lock: ArchiveLock
    private let files = FileManager.default

    let directory: URL
    let databaseURL: URL
    let backups: URL

    static func userDirectory() throws -> URL {
        try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        ).appendingPathComponent("Chernovik", isDirectory: true)
    }

    init(directory: URL) throws {
        self.directory = directory
        databaseURL = directory.appendingPathComponent("archive.sqlite3")
        backups = directory.appendingPathComponent("Backups", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true, attributes: Self.privateDirectory)
        lock = try ArchiveLock(url: directory.appendingPathComponent(".archive.lock"))
        database = try SQLiteDatabase(url: databaseURL, flags: SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        let id = try database.integer("PRAGMA application_id")
        let version = try database.integer("PRAGMA user_version")

        if try id == 0 && version == 0 && database.integer("SELECT count(*) FROM sqlite_schema") == 0 {
            try database.transaction {
                try database.run("""
                    CREATE TABLE entries (
                        id INTEGER PRIMARY KEY AUTOINCREMENT,
                        text TEXT NOT NULL,
                        created REAL NOT NULL
                    ) STRICT;
                    CREATE INDEX entries_by_date ON entries(created DESC, id DESC);
                    CREATE TABLE draft (
                        slot INTEGER PRIMARY KEY CHECK(slot = 1),
                        text TEXT NOT NULL
                    ) STRICT;
                    INSERT INTO draft (slot, text) VALUES (1, '');
                    CREATE TABLE last_deleted (
                        slot INTEGER PRIMARY KEY CHECK(slot = 1),
                        entry_id INTEGER NOT NULL,
                        text TEXT NOT NULL,
                        created REAL NOT NULL
                    ) STRICT;
                    PRAGMA application_id = \(Self.applicationID);
                    PRAGMA user_version = \(Self.schemaVersion);
                    """)
            }
        } else {
            try Self.validateHeader(database)
        }

        guard try database.text("PRAGMA journal_mode = WAL").lowercased() == "wal" else {
            throw DatabaseError.sqlite(SQLITE_CANTOPEN)
        }
        try database.run("PRAGMA synchronous = FULL; PRAGMA fullfsync = ON; PRAGMA checkpoint_fullfsync = ON;")
        try database.installSearchFunction()
    }

    func entries(matching search: String = "") throws -> [Entry] {
        let condition = search.isEmpty ? "" : "WHERE contains_text(text, ?)"
        let query = try database.prepare("SELECT id, text, created FROM entries \(condition) ORDER BY created DESC, id DESC")
        if !search.isEmpty { try query.bind(search, at: 1) }
        var entries: [Entry] = []
        while try query.next() {
            entries.append(Entry(
                id: query.integer(0), text: query.text(1),
                created: Date(timeIntervalSince1970: query.double(2))
            ))
        }
        return entries
    }

    func draft() throws -> String {
        try database.text("SELECT text FROM draft WHERE slot = 1")
    }

    func saveDraft(_ text: String) throws {
        let query = try database.prepare("UPDATE draft SET text = ? WHERE slot = 1")
        try query.bind(text, at: 1)
        try query.execute()
    }

    @discardableResult
    func add(_ text: String, at date: Date = Date()) throws -> Bool {
        guard hasText(text) else { return false }
        return try database.transaction {
            let query = try database.prepare("INSERT INTO entries (text, created) VALUES (?, ?)")
            try query.bind(text, at: 1)
            try query.bind(date.timeIntervalSince1970, at: 2)
            try query.execute()
            try saveDraft("")
            return true
        }
    }

    func edit(id: Int64, text: String) throws {
        guard hasText(text) else { return }
        let query = try database.prepare("UPDATE entries SET text = ? WHERE id = ?")
        try query.bind(text, at: 1)
        try query.bind(id, at: 2)
        try query.execute()
        guard sqlite3_changes(database.handle) == 1 else { throw DatabaseError.missingEntry }
    }

    func remove(id: Int64) throws {
        try database.transaction {
            let snapshot = try database.prepare("""
                INSERT OR REPLACE INTO last_deleted (slot, entry_id, text, created)
                SELECT 1, id, text, created FROM entries WHERE id = ?
                """)
            try snapshot.bind(id, at: 1)
            try snapshot.execute()
            guard sqlite3_changes(database.handle) == 1 else { throw DatabaseError.missingEntry }
            let remove = try database.prepare("DELETE FROM entries WHERE id = ?")
            try remove.bind(id, at: 1)
            try remove.execute()
        }
    }

    func canUndoDelete() throws -> Bool {
        try database.integer("SELECT EXISTS (SELECT 1 FROM last_deleted)") == 1
    }

    @discardableResult
    func undoDelete() throws -> Bool {
        try database.transaction {
            try database.run("""
                INSERT INTO entries (id, text, created)
                SELECT entry_id, text, created FROM last_deleted WHERE slot = 1
                """)
            let restored = sqlite3_changes(database.handle) == 1
            try database.run("DELETE FROM last_deleted")
            return restored
        }
    }

    func backupManually(to url: URL) throws {
        try checkUserDestination(url)
        try snapshot(to: url)
    }

    @discardableResult
    func backupIfNeeded(on date: Date = Date()) throws -> URL? {
        let day = Self.fileDate("yyyy-MM-dd", date)
        let target = backups.appendingPathComponent("Chernovik-\(day).sqlite3")
        guard !files.fileExists(atPath: target.path) else { return nil }
        let hasData = try database.integer("""
            SELECT EXISTS(SELECT 1 FROM entries)
                OR EXISTS(SELECT 1 FROM draft WHERE text <> '')
                OR EXISTS(SELECT 1 FROM last_deleted)
            """)
        guard hasData == 1 else { return nil }
        try createBackupDirectory()
        try snapshot(to: target)
        return target
    }

    @discardableResult
    func restore(from url: URL) throws -> URL {
        let current = try databaseURL.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        let requested = try url.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        guard url.resolvingSymlinksInPath().standardizedFileURL != databaseURL.resolvingSymlinksInPath().standardizedFileURL,
              current == nil || current?.isEqual(requested) != true else {
            throw DatabaseError.invalidArchive
        }
        let source = try SQLiteDatabase(url: url, flags: SQLITE_OPEN_READONLY)
        // Validate and copy the same read transaction, even if another process opens the file.
        try source.run("BEGIN")
        try Self.validateSnapshot(source)
        try createBackupDirectory()
        let stamp = Self.fileDate("yyyy-MM-dd_HH-mm-ss", Date())
        let suffix = UUID().uuidString.prefix(8)
        let safety = backups.appendingPathComponent("Before restore-\(stamp)-\(suffix).sqlite3")
        try snapshot(to: safety)
        try source.copy(to: database)
        return safety
    }

    func exportText(to url: URL) throws {
        try checkUserDestination(url)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "dd.MM.yyyy  HH:mm:ss  XXXXX"
        let sections = try entries().reversed().map {
            "[\(formatter.string(from: $0.created))]\n\($0.text)"
        }
        let body = sections.joined(separator: "\n\n")
        try Data((body.isEmpty ? "" : body + "\n").utf8).write(to: url, options: .atomic)
    }

    private func snapshot(to target: URL) throws {
        let temporary = target.deletingLastPathComponent()
            .appendingPathComponent(".Chernovik-\(UUID().uuidString).tmp")
        defer {
            for suffix in ["", "-journal", "-wal", "-shm"] {
                try? files.removeItem(atPath: temporary.path + suffix)
            }
        }
        try writeVerifiedSnapshot(to: temporary)
        let result = Darwin.rename(temporary.path, target.path)
        guard result == 0 else { throw DatabaseError.file(errno) }
    }

    private func writeVerifiedSnapshot(to temporary: URL) throws {
        let target = try SQLiteDatabase(url: temporary, flags: SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        try target.run("PRAGMA synchronous = FULL; PRAGMA fullfsync = ON;")
        try database.copy(to: target)
        guard try target.text("PRAGMA journal_mode = DELETE").lowercased() == "delete" else {
            throw DatabaseError.invalidArchive
        }
        try Self.validateSnapshot(target)
    }

    private func createBackupDirectory() throws {
        try files.createDirectory(at: backups, withIntermediateDirectories: true, attributes: Self.privateDirectory)
    }

    private func checkUserDestination(_ url: URL) throws {
        func comparablePath(_ url: URL) -> String {
            url.standardizedFileURL.resolvingSymlinksInPath().path
                .precomposedStringWithCanonicalMapping.lowercased()
        }
        let root = comparablePath(directory)
        let path = comparablePath(url)
        let parent = comparablePath(url.deletingLastPathComponent())
        guard path != root, !path.hasPrefix(root + "/"), parent != root, !parent.hasPrefix(root + "/") else {
            throw DatabaseError.protectedLocation
        }
    }

    private static func validateHeader(_ database: SQLiteDatabase) throws {
        guard try database.integer("PRAGMA application_id") == applicationID else {
            throw DatabaseError.invalidArchive
        }
        let version = try database.integer("PRAGMA user_version")
        if version > schemaVersion { throw DatabaseError.newerArchive }
        guard version == schemaVersion else { throw DatabaseError.invalidArchive }
    }

    private static func validateSnapshot(_ database: SQLiteDatabase) throws {
        try validateHeader(database)
        guard try database.text("PRAGMA integrity_check") == "ok",
              try database.integer("SELECT count(*) FROM sqlite_schema WHERE type = 'table' AND name IN ('entries', 'draft', 'last_deleted')") == 3,
              try database.integer("SELECT count(*) FROM draft WHERE slot = 1 AND typeof(text) = 'text'") == 1 else {
            throw DatabaseError.invalidArchive
        }
        _ = try database.prepare("SELECT id, text, created FROM entries LIMIT 0")
        _ = try database.prepare("SELECT slot, entry_id, text, created FROM last_deleted LIMIT 0")
    }

    private static func fileDate(_ format: String, _ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

private final class ArchiveLock {
    private let descriptor: Int32

    init(url: URL) throws {
        let fd = Darwin.open(url.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw DatabaseError.file(errno) }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            let code = errno
            Darwin.close(fd)
            throw code == EWOULDBLOCK ? DatabaseError.alreadyOpen : DatabaseError.file(code)
        }
        descriptor = fd
    }

    deinit { Darwin.close(descriptor) }
}
