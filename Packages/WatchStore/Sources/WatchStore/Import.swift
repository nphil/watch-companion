import Foundation
import GRDB
import WatchData
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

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

    /// `beforeCommit` lets tests cut an import off.
    func importFile(_ bytes: [UInt8], source: String?, defaultUTCOffset: Int,
                    beforeCommit: () throws -> Void) throws -> ImportResult {
        let contents = try? FileContents(bytes, defaultUTCOffset: defaultUTCOffset)
        let result: ImportResult = try importing.withLock { _ in
            let digest = String(Self.digest(bytes), radix: 16)
            var key = contents.flatMap { Self.key(of: $0.identity) } ?? "x-\(digest)"
            var previous: (path: String, size: Int)?
            // A longer copy of a growing file takes the shorter one's place. A file that shares the identity but
            // not the content is kept next to it, so that no byte is ever thrown away.
            while let row = try database.read({
                try Row.fetchOne($0, sql: "SELECT path, size FROM file WHERE key = ?", arguments: [key])
            }) {
                let old = [UInt8](try Data(contentsOf: files.appending(path: row["path"] as String)))
                if old == bytes || Self.covers(old, bytes) {
                    try note(source: source, size: bytes.count)
                    return .unchanged
                }
                if Self.covers(bytes, old) {
                    previous = (row["path"], row["size"])
                    break
                }
                key += "~\(digest)"
            }
            let path = "\(key)-\(digest).fit"
            try keep(bytes, as: path)
            try database.write { db in
                var writer = try Writer(db, now: now())
                if let contents { try writer.apply(contents, file: key) }
                try db.execute(sql: """
                    INSERT INTO file (key, path, size, type, damaged, decoder, utc_offset, imported)
                    VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT (key) DO UPDATE SET path = excluded.path,
                    size = excluded.size, type = excluded.type, damaged = excluded.damaged, decoder = excluded.decoder,
                    utc_offset = excluded.utc_offset, imported = excluded.imported
                    """, arguments: [key, path, bytes.count, contents?.identity.type,
                                     contents?.integrity.isIntact != true, Self.decoderVersion,
                                     contents?.utcOffset ?? defaultUTCOffset, now()])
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
            try Row.fetchAll(db, sql: "SELECT key, size, type, damaged, decoder, imported FROM file ORDER BY id").map {
                StoredFile(key: $0["key"], size: $0["size"], type: $0["type"], isDamaged: $0["damaged"],
                           decoderVersion: $0["decoder"], imported: $0["imported"])
            }
        }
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
                let before = try Row.fetchAll(db, sql: "SELECT metric, hour, seq, removed, data FROM chunk")
                try db.execute(sql: """
                    UPDATE chunk SET n = 0, lo = NULL, hi = NULL, total = NULL, data = x'';
                    DELETE FROM total;
                    DELETE FROM fact;
                    """)
                var writer = try Writer(db, now: now())
                let stored = try Row.fetchAll(db, sql: "SELECT key, path, utc_offset FROM file ORDER BY id")
                for row in stored {
                    let bytes = [UInt8](try Data(contentsOf: files.appending(path: row["path"] as String)))
                    let contents = try? FileContents(bytes, defaultUTCOffset: row["utc_offset"])
                    if let contents { try writer.apply(contents, file: row["key"]) }
                    try db.execute(sql: "UPDATE file SET decoder = ?, damaged = ? WHERE key = ?",
                                   arguments: [Self.decoderVersion, contents?.integrity.isIntact != true,
                                               row["key"] as String])
                }
                try writer.refreshNights(from: 0, to: .max)
                for row in before {
                    let key: StatementArguments = [row["metric"] as Int, row["hour"] as Int]
                    let now = try Data.fetchOne(db, sql: "SELECT data FROM chunk WHERE metric = ? AND hour = ?",
                                                arguments: key) ?? Data()
                    let old: Data = row["data"]
                    if now == old {
                        try db.execute(sql: "UPDATE chunk SET seq = ?, removed = ? WHERE metric = ? AND hour = ?",
                                       arguments: [row["seq"] as Int, row["removed"] as Int] + key)
                    } else if !Set(Blob.points(old, hour: 0).map(\.time))
                                .isSubset(of: Blob.points(now, hour: 0).map(\.time)) {
                        let number = writer.next()
                        try db.execute(sql: "UPDATE chunk SET seq = ?, removed = ? WHERE metric = ? AND hour = ?",
                                       arguments: [number, number] + key)
                    }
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
        guard rename(part.path(percentEncoded: false), place.path(percentEncoded: false)) == 0 else {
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

    /// The same file of the watch keeps its key while it grows.
    private static func key(of identity: FileIdentity) -> String? {
        guard let created = identity.created else { return nil }
        let numbers = [identity.type, identity.manufacturer, identity.product, identity.serial, identity.number]
        return (numbers.map { $0 ?? 0 } + [Int(created.timeIntervalSince1970)])
            .map(String.init).joined(separator: "-")
    }

    /// Whether `longer` holds every record of `shorter`: all but the header (it gives the length) and the two
    /// checksum bytes at the end.
    private static func covers(_ longer: [UInt8], _ shorter: [UInt8]) -> Bool {
        guard let header = shorter.first.map(Int.init), longer.first.map(Int.init) == header,
              shorter.count > header + 2, longer.count >= shorter.count else { return false }
        return longer[header..<shorter.count - 2] == shorter[header..<shorter.count - 2]
    }

    /// FNV-1a: tells two files apart by name.
    private static func digest(_ bytes: [UInt8]) -> UInt64 {
        bytes.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }
}
