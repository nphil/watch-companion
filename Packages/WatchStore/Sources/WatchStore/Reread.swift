import Foundation
import GRDB
import Synchronization
import WatchData

/// Reading all kept files again, after an update that understands them better.
///
/// It happens in a second database next to the store's, a few files at a time, so that everything keeps showing the old
/// values and taking new files meanwhile. When all files are in it, what came out differently moves over in one
/// transaction. A second database that was left halfway is gone on with.
extension WatchStore {
    // Every table stands in one of these three lists; a test sees to it.

    /// Those that follow from the files alone and that nobody is told about by a change number. A new one needs no more
    /// than its name here.
    static let plainTables = ["total", "fact", "recovery", "training_load", "vo2_max", "workout_minute", "way", "sleep_need",
                              "readiness", "load_ratio", "race", "fitness_age", "effort"]
    /// Those with change numbers, each moved in its own way.
    static let numberedTables = ["chunk", "day", "night", "activity"]
    /// What the files do not say.
    static let ownTables = ["meta", "file", "source", "cursor", "edit", "gone"]

    /// Reads the kept files again if an older reader or store has read them, and returns how many it read. Zero also when
    /// this is going on already. Cancelling it, or the end of the app, loses nothing: the next call goes on.
    @discardableResult
    public func readAgain() async throws -> Int {
        let isFree = isReadingAgain.withLock { isBusy in
            defer { isBusy = true }
            return !isBusy
        }
        guard isFree else { return 0 }
        defer { isReadingAgain.withLock { $0 = false } }
        guard try hasOldFiles() else {
            try? FileManager.default.removeItem(at: againFolder)
            return 0
        }
        let again = try openAgain()
        var count = 0
        while true {
            try Task.checkCancellation()
            let read = try readSome(into: again)
            count += read
            if read == 0 {
                try compare(again)
                try Task.checkCancellation()
                // A file that came in the meantime is read as well.
                if try moveOver(from: again) { break }
            }
            await Task.yield()
        }
        try again.close()
        try? FileManager.default.removeItem(at: againFolder)
        announce()
        return count
    }

    private var againFolder: URL { folder.appending(path: "again", directoryHint: .isDirectory) }
    private var againPath: String { againFolder.appending(path: "again.sqlite").path(percentEncoded: false) }

    private func hasOldFiles() throws -> Bool {
        try database.read {
            try Bool.fetchOne($0, sql: "SELECT EXISTS(SELECT 1 FROM file WHERE reader < ? OR store < ?)",
                              arguments: [reader.version, Self.version]) ?? false
        }
    }

    /// The second database, with the store's own beside it as `shown`. One that another version began starts anew.
    private func openAgain() throws -> DatabaseQueue {
        let versions = "\(reader.version).\(Self.version)"
        func open() throws -> DatabaseQueue {
            var folder = againFolder
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            #if canImport(Darwin)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            #endif
            var configuration = Configuration()
            configuration.prepareDatabase { db in
                // Losing the last files on a power cut is fine: they are read again.
                try db.execute(sql: "PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL")
                db.add(function: DatabaseFunction("has_lost", argumentCount: 2, pure: true) { values in
                    func times(_ value: DatabaseValue) -> Set<Int> {
                        Set(Blob.points(Data.fromDatabaseValue(value) ?? Data(), hour: 0).map(\.time))
                    }
                    return !times(values[0]).isSubset(of: times(values[1]))
                })
                db.add(function: DatabaseFunction("is_same_night", argumentCount: 2, pure: true) { values in
                    func night(_ value: DatabaseValue) throws -> Night {
                        var night = try JSONDecoder().decode(Night.self, from: Data.fromDatabaseValue(value) ?? Data())
                        night.updated = 0
                        return night
                    }
                    return try night(values[0]) == night(values[1])
                })
            }
            let again = try DatabaseQueue(path: againPath, configuration: configuration)
            try Self.migrator.migrate(again)
            return again
        }
        var again = try open()
        let begun = try again.read { try String.fetchOne($0, sql: "SELECT value FROM meta WHERE key = 'versions'") }
        if let begun, begun != versions {
            try again.close()
            try FileManager.default.removeItem(at: againFolder)
            again = try open()
        }
        try again.writeWithoutTransaction { db in
            try db.execute(sql: "INSERT OR REPLACE INTO meta VALUES ('versions', ?)", arguments: [versions])
            try db.execute(sql: "ATTACH DATABASE ? AS shown",
                           arguments: [folder.appending(path: "watch.sqlite").path(percentEncoded: false)])
        }
        return again
    }

    /// Reads the oldest files that are not in the second database yet, for a moment. Zero when none is left.
    private func readSome(into again: DatabaseQueue) throws -> Int {
        var count = 0
        try again.writeWithoutTransaction { db in
            // Not an immediate one: that would hold up everyone who writes to the store.
            try db.inTransaction(.deferred) {
                let rows = try Row.fetchAll(db, sql: """
                    SELECT shown.key, shown.path, shown.size, shown.utc_offset, shown.imported FROM shown.file AS shown
                    LEFT JOIN main.file AS read ON read.key = shown.key WHERE read.path IS NOT shown.path ORDER BY shown.id LIMIT 500
                    """)
                guard !rows.isEmpty else { return .rollback }
                // Days and nights stay even when their file says nothing of them any more, and nights keep their names.
                for table in ["day", "night"] {
                    try db.execute(sql: "INSERT OR IGNORE INTO main.\(table) SELECT * FROM shown.\(table)")
                }
                var writer = try Writer(db, now: now())
                let end = ContinuousClock.now + .milliseconds(250)
                for row in rows where count == 0 || ContinuousClock.now < end {
                    let key: String = row[0], path: String = row[1]
                    guard let data = try? Data(contentsOf: files.appending(path: path)) else {
                        // A longer copy has just taken its place: that one is read next time. Otherwise the old values stay.
                        guard try database.read({
                            try String.fetchOne($0, sql: "SELECT path FROM file WHERE key = ?", arguments: [key])
                        }) == path else { continue }
                        throw CocoaError(.fileReadNoSuchFile)
                    }
                    let report = reader.read([UInt8](data), defaultUTCOffset: row[3])
                    if let report { try writer.apply(report, file: key) }
                    try Self.note(db, StoredFile(key: key, size: row[2], isDamaged: report?.isIntact != true,
                                                 readerVersion: reader.version, imported: row[4]), path: path, utcOffset: row[3])
                    count += 1
                }
                try writer.finish()
                return .commit
            }
        }
        return count
    }

    /// Lists what came out differently, so that moving it over is short.
    private func compare(_ again: DatabaseQueue) throws {
        try again.writeWithoutTransaction { db in
            try db.inTransaction(.deferred) {
                var writer = try Writer(db, now: now())
                try writer.refreshNights(from: 0, to: .max)
                func list(_ name: String, _ select: String) throws {
                    try db.execute(sql: "DROP TABLE IF EXISTS main.\(name); CREATE TABLE main.\(name) AS \(select)")
                }
                for table in Self.plainTables {
                    try list("new_\(table)", "SELECT * FROM main.\(table) EXCEPT SELECT * FROM shown.\(table)")
                    try list("old_\(table)", "SELECT * FROM shown.\(table) EXCEPT SELECT * FROM main.\(table)")
                }
                // By the hour, as the writer numbers them. An hour that lost everything stays, empty.
                try list("new_chunk", """
                    SELECT new.metric, new.hour, new.n, new.lo, new.hi, new.total, new.data,
                        old.data IS NOT NULL AND has_lost(old.data, new.data) AS lost
                    FROM main.chunk AS new LEFT JOIN shown.chunk AS old ON old.metric = new.metric AND old.hour = new.hour
                    WHERE (new.n, new.lo, new.hi, new.total, new.data) IS NOT (old.n, old.lo, old.hi, old.total, old.data)
                        AND (new.n > 0 OR old.n IS NOT NULL)
                    UNION ALL SELECT old.metric, old.hour, 0, NULL, NULL, NULL, x'', 1
                    FROM shown.chunk AS old LEFT JOIN main.chunk AS new ON new.metric = old.metric AND new.hour = old.hour
                    WHERE new.hour IS NULL AND old.n > 0
                    ORDER BY 2, 1
                    """)
                // The change number is the last column.
                let columns = try db.columns(in: "day").dropLast().map(\.name).joined(separator: ", ")
                try list("new_day", "SELECT \(columns) FROM main.day EXCEPT SELECT \(columns) FROM shown.day ORDER BY 1")
                try list("new_night", """
                    SELECT new.* FROM main.night AS new LEFT JOIN shown.night AS old ON old.id = new.id
                    WHERE old.id IS NULL OR old.deleted <> new.deleted OR NOT is_same_night(old.record, new.record) ORDER BY new.start
                    """)
                return .commit
            }
        }
    }

    /// Everything that differs, in one transaction. False if there is a file the second database does not have yet.
    private func moveOver(from again: DatabaseQueue) throws -> Bool {
        try importing.withLock { _ in
            let isComplete = try again.read {
                try !Bool.fetchOne($0, sql: """
                    SELECT EXISTS(SELECT 1 FROM shown.file AS shown LEFT JOIN main.file AS read ON read.key = shown.key
                    WHERE read.path IS NOT shown.path)
                    """)!
            }
            guard isComplete else { return false }
            try database.writeWithoutTransaction { db in
                try db.execute(sql: "ATTACH DATABASE ? AS again", arguments: [againPath])
                defer { try? db.execute(sql: "DETACH DATABASE again") }
                try db.inTransaction(.immediate) {
                    try Self.moveOver(db, now: now())
                    return .commit
                }
            }
            return true
        }
    }

    private static func moveOver(_ db: Database, now: Int) throws {
        for table in plainTables {
            let key = try db.primaryKey(table).columns.joined(separator: ", ")
            try db.execute(sql: """
                DELETE FROM main.\(table) WHERE (\(key)) IN (SELECT \(key) FROM again.old_\(table));
                INSERT INTO main.\(table) SELECT * FROM again.new_\(table);
                """)
        }
        var writer = try Writer(db, now: now)
        /// `insert` takes the number before the first new one.
        func number(_ list: String, _ insert: String) throws {
            try db.execute(sql: insert, arguments: ["number": writer.number])
            writer.number += try Int.fetchOne(db, sql: "SELECT count(*) FROM again.\(list)") ?? 0
        }
        try number("new_chunk", """
            INSERT INTO main.chunk SELECT metric, hour, :number + rowid, iif(lost, :number + rowid, 0), n, lo, hi, total, data
            FROM again.new_chunk WHERE true ORDER BY rowid ON CONFLICT (metric, hour) DO UPDATE SET
            seq = excluded.seq, removed = max(removed, excluded.removed), n = excluded.n, lo = excluded.lo,
            hi = excluded.hi, total = excluded.total, data = excluded.data
            """)
        try number("new_day", "INSERT OR REPLACE INTO main.day SELECT *, :number + rowid FROM again.new_day")
        let columns = try db.columns(in: "night").dropLast().map(\.name).map { "\"\($0)\"" }.joined(separator: ", ")
        try number("new_night", "INSERT OR REPLACE INTO main.night SELECT \(columns), :number + rowid FROM again.new_night")
        for id in try String.fetchAll(db, sql: "SELECT id FROM main.activity WHERE id NOT IN (SELECT id FROM again.activity)") {
            try writer.removeActivity(id)
        }
        for row in try Row.fetchAll(db, sql: "SELECT record, file FROM again.activity ORDER BY start") {
            try writer.addActivity(JSONDecoder().decode(ActivitySummary.self, from: row[0] as Data), file: row[1])
        }
        try db.execute(sql: """
            DELETE FROM main.way WHERE activity NOT IN (SELECT id FROM main.activity);
            DELETE FROM main.effort WHERE activity NOT IN (SELECT id FROM main.activity);
            UPDATE main.file SET (reader, store, damaged) =
                (SELECT reader, store, damaged FROM again.file AS read WHERE read.key = main.file.key);
            """)
        try writer.finish()
    }
}
