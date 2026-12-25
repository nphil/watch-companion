import Foundation
import GRDB
import WatchData
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// In one step, over what is there. The store has a `rename` of its own.
private func move(_ part: String, _ place: String) -> Int32 { rename(part, place) }

extension WatchStore {
    /// Keeps a file of the watch and everything it says. When this returns, both are on the disk, so the watch may
    /// be told that the file is synced. Throwing leaves the store as it was.
    ///
    /// `source` is the name the watch lists the file under, for `hasFile`. `defaultUTCOffset` (seconds) is used
    /// for files that carry no time zone of their own, normally the phone's.
    @discardableResult
    public func importFile(_ bytes: [UInt8], source: String? = nil, defaultUTCOffset: Int) throws -> ImportResult {
        try importFile(bytes, source: source, defaultUTCOffset: defaultUTCOffset, beforeCommit: {})
    }

    /// Many files in one go, as the whole history brings them. What each became, in the same order.
    public func importFiles(_ files: [[UInt8]], defaultUTCOffset: Int) throws -> [ImportResult] {
        try files.map { try importFile($0, defaultUTCOffset: defaultUTCOffset) }
    }

    /// `beforeCommit` lets tests cut an import off.
    func importFile(_ bytes: [UInt8], source: String?, defaultUTCOffset: Int,
                    beforeCommit: () throws -> Void) throws -> ImportResult {
        let report = reader.read(bytes, defaultUTCOffset: defaultUTCOffset)
        let result: ImportResult = try importing.withLock { _ in
            let digest = String(Self.digest(bytes), radix: 16)
            var key = report?.key ?? "x-\(digest)"
            var previous: (path: String, size: Int)?
            // A longer copy of a growing file takes the shorter one's place. A file that shares the identity but
            // not the content is kept next to it, so that no byte is ever thrown away.
            while let row = try database.read({
                try Row.fetchOne($0, sql: "SELECT path, size FROM file WHERE key = ?", arguments: [key])
            }) {
                let old = [UInt8](try Data(contentsOf: files.appending(path: row["path"] as String)))
                if old == bytes || reader.covers(old, bytes) {
                    try note(source: source, size: bytes.count)
                    return .unchanged
                }
                if reader.covers(bytes, old) {
                    previous = (row["path"], row["size"])
                    break
                }
                key += "~\(digest)"
            }
            let path = "\(key)-\(digest).bin"
            try keep(bytes, as: path)
            try database.write { db in
                var writer = try Writer(db, now: now())
                if let report { try writer.apply(report, file: key) }
                try db.execute(sql: """
                    INSERT INTO file (key, path, size, damaged, reader, store, utc_offset, imported)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT (key) DO UPDATE SET path = excluded.path,
                    size = excluded.size, damaged = excluded.damaged, reader = excluded.reader,
                    store = excluded.store, utc_offset = excluded.utc_offset, imported = excluded.imported
                    """, arguments: [key, path, bytes.count, report?.isIntact != true, reader.version, Self.version,
                                     report?.utcOffset ?? defaultUTCOffset, now()])
                if let source { try Self.note(db, source: source, size: bytes.count) }
                try writer.finish()
                try beforeCommit()
            }
            if let previous, previous.path != path {
                try? FileManager.default.removeItem(at: files.appending(path: previous.path))
            }
            return previous == nil ? .added : .updated
        }
        if result != .unchanged { announce() }
        return result
    }

    /// Whether a file the watch lists under this name and size is stored already.
    public func hasFile(source: String, size: Int) throws -> Bool {
        try database.read {
            try Bool.fetchOne($0, sql: "SELECT EXISTS(SELECT 1 FROM source WHERE name = ? AND size = ?)",
                              arguments: [source, size]) ?? false
        }
    }

    public func storedFiles() throws -> [StoredFile] {
        try database.read { db in
            try Row.fetchAll(db, sql: "SELECT key, size, damaged, reader, imported FROM file ORDER BY id").map {
                StoredFile(key: $0["key"], size: $0["size"], isDamaged: $0["damaged"], readerVersion: $0["reader"],
                           imported: $0["imported"])
            }
        }
    }

    /// Where the raw files lie, oldest first, for sharing them.
    public func fileURLs() throws -> [URL] {
        try database.read { try String.fetchAll($0, sql: "SELECT path FROM file ORDER BY id") }
            .map { files.appending(path: $0) }
    }

    /// The raw bytes of a stored file.
    public func bytes(ofFile key: String) throws -> [UInt8]? {
        let path = try database.read {
            try String.fetchOne($0, sql: "SELECT path FROM file WHERE key = ?", arguments: [key])
        }
        return try path.map { [UInt8](try Data(contentsOf: files.appending(path: $0))) }
    }

    /// Computes everything again from the kept files, in one go. Changes are only counted where the outcome differs.
    public func recompute() throws {
        try importing.withLock { _ in
            try database.write { db in
                let chunks = try Row.fetchAll(db, sql: "SELECT metric, hour, seq, removed, data FROM chunk")
                // Day and night rows stay, but get new numbers while only part of the files has been read again.
                let days = try Row.fetchAll(db, sql: "SELECT * FROM day")
                let nights = try Row.fetchAll(db, sql: "SELECT id, record, deleted, seq FROM night")
                try db.execute(sql: """
                    UPDATE chunk SET n = 0, lo = NULL, hi = NULL, total = NULL, data = x'';
                    DELETE FROM total;
                    DELETE FROM fact;
                    DELETE FROM recovery;
                    DELETE FROM training_load;
                    DELETE FROM vo2_max;
                    DELETE FROM workout_minute;
                    """)
                try Self.clearReadiness(db)
                var writer = try Writer(db, now: now())
                let start = writer.number
                let stored = try Row.fetchAll(db, sql: "SELECT key, path, utc_offset FROM file ORDER BY id")
                for row in stored {
                    let bytes = [UInt8](try Data(contentsOf: files.appending(path: row["path"] as String)))
                    let report = reader.read(bytes, defaultUTCOffset: row["utc_offset"])
                    if let report { try writer.apply(report, file: row["key"]) }
                    try db.execute(sql: "UPDATE file SET reader = ?, store = ?, damaged = ? WHERE key = ?",
                                   arguments: [reader.version, Self.version, report?.isIntact != true,
                                               row["key"] as String])
                }
                try writer.refreshNights(from: 0, to: .max)
                // A sample that left a new hour only while the files were read in turn was never seen by anyone.
                try db.execute(sql: "UPDATE chunk SET removed = 0 WHERE removed > ?", arguments: [start])
                for row in chunks {
                    let key: StatementArguments = [row["metric"] as Int, row["hour"] as Int]
                    let now = try Data.fetchOne(db, sql: "SELECT data FROM chunk WHERE metric = ? AND hour = ?",
                                                arguments: key) ?? Data()
                    let old: Data = row["data"]
                    var number: Int = row["seq"], removed: Int = row["removed"]
                    if now != old {
                        number = try Int.fetchOne(db, sql: "SELECT seq FROM chunk WHERE metric = ? AND hour = ?",
                                                  arguments: key) ?? number
                        if !Set(Blob.points(old, hour: 0).map(\.time))
                            .isSubset(of: Blob.points(now, hour: 0).map(\.time)) {
                            number = writer.next()
                            removed = number
                        }
                    }
                    try db.execute(sql: "UPDATE chunk SET seq = ?, removed = ? WHERE metric = ? AND hour = ?",
                                   arguments: [number, removed] + key)
                }
                for old in days {
                    let day: Int = old["day"]
                    let new = try Row.fetchOne(db, sql: "SELECT * FROM day WHERE day = ?", arguments: [day])
                    // The change number is the last column.
                    if new?.databaseValues.dropLast().elementsEqual(old.databaseValues.dropLast()) == true {
                        try db.execute(sql: "UPDATE day SET seq = ? WHERE day = ?", arguments: [old["seq"] as Int, day])
                    }
                }
                func content(_ record: Data) throws -> Night {
                    var night = try JSONDecoder().decode(Night.self, from: record)
                    night.updated = 0
                    return night
                }
                for old in nights {
                    let id: String = old["id"], record: Data = old["record"]
                    guard let new = try Row.fetchOne(db, sql: "SELECT record, deleted FROM night WHERE id = ?",
                                                     arguments: [id]),
                          new["deleted"] as Bool == old["deleted"] as Bool,
                          try content(new["record"]) == content(record) else { continue }
                    try db.execute(sql: "UPDATE night SET record = ?, seq = ? WHERE id = ?",
                                   arguments: [record, old["seq"] as Int, id])
                }
                try writer.finish()
            }
        }
        announce()
    }

    // MARK: The raw files

    /// Writes a file so that it is complete and on the disk, or not there at all.
    private func keep(_ bytes: [UInt8], as name: String) throws {
        let place = files.appending(path: name)
        let part = files.appending(path: name + ".part")
        try Data(bytes).write(to: part)
        let handle = try FileHandle(forWritingTo: part)
        try handle.synchronize()
        try handle.close()
        guard move(part.path(percentEncoded: false), place.path(percentEncoded: false)) == 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
        // The new name is in the folder's entry, which needs its own flush.
        let folder = open(files.path(percentEncoded: false), O_RDONLY)
        guard folder >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(folder) }
        guard fsync(folder) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    private func note(source: String?, size: Int) throws {
        guard let source else { return }
        try database.write { try Self.note($0, source: source, size: size) }
    }

    private static func note(_ db: Database, source: String, size: Int) throws {
        try db.execute(sql: "INSERT OR REPLACE INTO source VALUES (?, ?)", arguments: [source, size])
    }

    /// FNV-1a: tells two files apart by name.
    private static func digest(_ bytes: [UInt8]) -> UInt64 {
        bytes.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }
}
