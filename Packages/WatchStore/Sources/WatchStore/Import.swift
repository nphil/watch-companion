import Dispatch
import Foundation
import GRDB
import Synchronization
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
        try importFiles([bytes], source: source, defaultUTCOffset: defaultUTCOffset, beforeCommit: {})[0]
    }

    /// Many files in one go, as a whole history brings them: all of them are kept, or none when this throws. What each
    /// became, in the same order. Pass about a hundred at a time: they are read in memory, and a watch that is
    /// syncing waits until they are written.
    public func importFiles(_ files: [[UInt8]], defaultUTCOffset: Int) throws -> [ImportResult] {
        try importFiles(files, source: nil, defaultUTCOffset: defaultUTCOffset, beforeCommit: {})
    }

    /// `beforeCommit` lets tests cut an import off.
    func importFiles(_ all: [[UInt8]], source: String?, defaultUTCOffset: Int, beforeCommit: () throws -> Void) throws -> [ImportResult] {
        let reports = try Self.inParallel(all.count) { reader.read(all[$0], defaultUTCOffset: defaultUTCOffset) }
        let results: [ImportResult] = try importing.withLock { _ in
            var results: [ImportResult] = []
            /// The files of this call that stay, by key.
            var kept: [String: (path: String, bytes: [UInt8])] = [:]
            var changes: [(key: String, path: String, index: Int)] = []
            var replaced: [String] = []
            for (index, bytes) in all.enumerated() {
                let digest = String(Self.digest(bytes), radix: 16)
                var key = reports[index]?.key ?? "x-\(digest)"
                var result = ImportResult.added
                // A longer copy of a growing file takes the shorter one's place. A file that shares the identity but
                // not the content is kept next to it, so that no byte is ever thrown away.
                while let old = try kept[key] ?? held(key) {
                    if old.bytes == bytes || reader.covers(old.bytes, bytes) {
                        result = .unchanged
                        break
                    }
                    if reader.covers(bytes, old.bytes) {
                        result = .updated
                        if kept[key] == nil { replaced.append(old.path) }
                        break
                    }
                    key += "~\(digest)"
                }
                results.append(result)
                guard result != .unchanged else { continue }
                let path = "\(key)-\(digest).bin"
                kept[key] = (path, bytes)
                changes.append((key, path, index))
            }
            let writes = Array(kept.values)
            try keep(writes)
            try database.write { db in
                var writer = try Writer(db, now: now())
                for change in changes {
                    let report = reports[change.index]
                    if let report { try writer.apply(report, file: change.key) }
                    try Self.note(db, StoredFile(key: change.key, size: all[change.index].count, isDamaged: report?.isIntact != true,
                                                 readerVersion: reader.version, imported: now()),
                                  path: change.path, utcOffset: report?.utcOffset ?? defaultUTCOffset)
                }
                if let source {
                    try db.execute(sql: "INSERT OR REPLACE INTO source VALUES (?, ?)", arguments: [source, all[0].count])
                }
                try writer.finish()
                try beforeCommit()
            }
            for path in replaced where !writes.contains(where: { $0.path == path }) {
                try? FileManager.default.removeItem(at: files.appending(path: path))
            }
            return results
        }
        if results.contains(where: { $0 != .unchanged }) { announce() }
        return results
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
    public func bytes(ofFile key: String) throws -> [UInt8]? { try held(key)?.bytes }

    // MARK: The raw files

    private func held(_ key: String) throws -> (path: String, bytes: [UInt8])? {
        try database.read { try String.fetchOne($0, sql: "SELECT path FROM file WHERE key = ?", arguments: [key]) }
            .map { ($0, [UInt8](try Data(contentsOf: files.appending(path: $0)))) }
    }

    /// Enters a file that is kept, or its longer copy.
    static func note(_ db: Database, _ file: StoredFile, path: String, utcOffset: Int) throws {
        try db.execute(sql: """
            INSERT INTO file (key, path, size, damaged, reader, store, utc_offset, imported)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT (key) DO UPDATE SET path = excluded.path,
            size = excluded.size, damaged = excluded.damaged, reader = excluded.reader,
            store = excluded.store, utc_offset = excluded.utc_offset, imported = excluded.imported
            """, arguments: [file.key, path, file.size, file.isDamaged, file.readerVersion, version, utcOffset, file.imported])
    }

    /// Writes files so that each is complete and on the disk, or not there at all.
    private func keep(_ all: [(path: String, bytes: [UInt8])]) throws {
        guard !all.isEmpty else { return }
        _ = try Self.inParallel(all.count) { index in
            let place = files.appending(path: all[index].path)
            let part = files.appending(path: all[index].path + ".part")
            try Data(all[index].bytes).write(to: part)
            let handle = try FileHandle(forWritingTo: part)
            try handle.synchronize()
            try handle.close()
            guard move(part.path(percentEncoded: false), place.path(percentEncoded: false)) == 0 else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        // The new names are in the folder's entry, which needs its own flush.
        let folder = open(files.path(percentEncoded: false), O_RDONLY)
        guard folder >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(folder) }
        guard fsync(folder) == 0 else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Does the work for each index on all cores. The results in order, or the first error.
    private static func inParallel<Value: Sendable>(_ count: Int, _ work: @Sendable (Int) throws -> Value) throws -> [Value] {
        let results = Mutex([Result<Value, any Error>?](repeating: nil, count: count))
        DispatchQueue.concurrentPerform(iterations: count) { index in
            let result = Result { try work(index) }
            results.withLock { $0[index] = result }
        }
        return try results.withLock { try $0.compactMap { try $0?.get() } }
    }

    /// FNV-1a: tells two files apart by name.
    private static func digest(_ bytes: [UInt8]) -> UInt64 {
        bytes.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }
}
