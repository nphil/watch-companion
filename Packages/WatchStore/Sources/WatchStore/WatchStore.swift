import Foundation
import GRDB
import Synchronization
import WatchData

/// The app's memory: one SQLite database and the watch's files as they came, in one folder.
///
/// Every call blocks until it is done; call from any thread.
public final class WatchStore: Sendable {
    /// Raise when the store computes something else from the same reports: `readAgain` then computes everything again
    /// from the kept files, as after a new version of the reader.
    static let version = 4

    let folder: URL
    let reader: any WatchReader
    let database: DatabasePool
    let files: URL
    /// One import at a time, so that nobody removes a file another import is about to use.
    let importing = Mutex(())
    let isReadingAgain = Mutex(false)
    private let listeners = Mutex<[UUID: AsyncStream<Void>.Continuation]>([:])
    let now: @Sendable () -> Int

    /// `folder` belongs to one watch, whose files `reader` reads. Opening is always quick; call `readAgain` afterwards.
    public convenience init(folder: URL, reader: any WatchReader) throws {
        try self.init(folder: folder, reader: reader, now: { Int(Date().timeIntervalSince1970) })
    }

    init(folder: URL, reader: any WatchReader, now: @escaping @Sendable () -> Int) throws {
        self.folder = folder
        self.reader = reader
        self.now = now
        files = folder.appending(path: "files", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: true)
        var configuration = Configuration()
        configuration.prepareDatabase { db in
            // A commit returns only once it is on the disk, also on Apple's drives.
            try db.execute(sql: "PRAGMA fullfsync = 1; PRAGMA checkpoint_fullfsync = 1")
        }
        database = try DatabasePool(path: folder.appending(path: "watch.sqlite").path(percentEncoded: false),
                                    configuration: configuration)
        // The pool picks NORMAL, which can lose the last commits on a power cut.
        try database.writeWithoutTransaction { try $0.execute(sql: "PRAGMA synchronous = FULL") }
        try Self.migrator.migrate(database)
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("1") { db in
            try db.execute(sql: """
                CREATE TABLE meta (key TEXT PRIMARY KEY, value) WITHOUT ROWID;
                CREATE TABLE file (id INTEGER PRIMARY KEY, key TEXT UNIQUE NOT NULL, path TEXT NOT NULL,
                    size INTEGER NOT NULL, damaged INTEGER NOT NULL, reader INTEGER NOT NULL, store INTEGER NOT NULL,
                    utc_offset INTEGER NOT NULL, imported INTEGER NOT NULL);
                CREATE TABLE source (name TEXT PRIMARY KEY, size INTEGER NOT NULL) WITHOUT ROWID;
                CREATE TABLE chunk (metric INTEGER, hour INTEGER, seq INTEGER NOT NULL, removed INTEGER NOT NULL,
                    n INTEGER NOT NULL, lo REAL, hi REAL, total REAL, data BLOB NOT NULL,
                    PRIMARY KEY (metric, hour)) WITHOUT ROWID;
                CREATE INDEX chunk_seq ON chunk (seq);
                CREATE TABLE total (day INTEGER, t INTEGER, type INTEGER, utc_offset INTEGER NOT NULL, steps INTEGER,
                    distance REAL, kcal INTEGER, moderate INTEGER, vigorous INTEGER, ascent REAL,
                    PRIMARY KEY (day, t, type)) WITHOUT ROWID;
                CREATE TABLE fact (day INTEGER, key INTEGER, t INTEGER NOT NULL, value REAL NOT NULL,
                    PRIMARY KEY (day, key)) WITHOUT ROWID;
                CREATE TABLE day (day INTEGER PRIMARY KEY, utc_offset INTEGER NOT NULL, asOf INTEGER NOT NULL,
                    steps INTEGER, distance REAL, activeCalories INTEGER, totalCalories INTEGER, floors INTEGER,
                    intensityMinutes INTEGER, restingHeartRate INTEGER, stepGoal INTEGER, hrvLastNight INTEGER,
                    hrvWeek INTEGER, hrvLow INTEGER, hrvHigh INTEGER, hrvStatus INTEGER, seq INTEGER NOT NULL);
                CREATE INDEX day_seq ON day (seq);
                CREATE TABLE night (id TEXT PRIMARY KEY, start INTEGER NOT NULL, "end" INTEGER NOT NULL,
                    day INTEGER NOT NULL, nap INTEGER NOT NULL, deleted INTEGER NOT NULL, sleepScore INTEGER,
                    sleepMinutes INTEGER NOT NULL, record BLOB NOT NULL, seq INTEGER NOT NULL);
                CREATE INDEX night_seq ON night (seq);
                CREATE INDEX night_day ON night (day);
                CREATE TABLE activity (id TEXT PRIMARY KEY, start INTEGER NOT NULL, file TEXT NOT NULL,
                    record BLOB NOT NULL, seq INTEGER NOT NULL);
                CREATE INDEX activity_seq ON activity (seq);
                CREATE INDEX activity_start ON activity (start);
                CREATE TABLE cursor (destination TEXT PRIMARY KEY, seq INTEGER NOT NULL) WITHOUT ROWID;
                """)
        }
        migrator.registerMigration("2") { db in
            try db.execute(sql: """
                CREATE TABLE recovery (t INTEGER PRIMARY KEY, minutes INTEGER NOT NULL);
                CREATE TABLE training_load (day INTEGER, weekly INTEGER, t INTEGER NOT NULL, load INTEGER NOT NULL,
                    low INTEGER, high INTEGER, PRIMARY KEY (day, weekly)) WITHOUT ROWID;
                CREATE TABLE vo2_max (cycling INTEGER, day INTEGER, t INTEGER NOT NULL, value REAL NOT NULL,
                    PRIMARY KEY (cycling, day)) WITHOUT ROWID;
                CREATE TABLE workout_minute (t INTEGER PRIMARY KEY, activity TEXT NOT NULL, value REAL,
                    shown INTEGER NOT NULL);
                CREATE INDEX workout_minute_activity ON workout_minute (activity);
                """)
        }
        migrator.registerMigration("3") { db in
            try db.execute(sql: """
                CREATE TABLE way (activity TEXT PRIMARY KEY, line BLOB NOT NULL) WITHOUT ROWID;
                CREATE TABLE edit (activity TEXT PRIMARY KEY, own TEXT, name TEXT, removed INTEGER NOT NULL) WITHOUT ROWID;
                """)
        }
        migrator.registerMigration("sleep") { try createSleepTables($0) }
        registerReadiness(&migrator)
        effortTable(&migrator)
        migrator.registerMigration("years") { db in
            try db.execute(sql: """
                CREATE TABLE gone (activity TEXT PRIMARY KEY, seq INTEGER NOT NULL) WITHOUT ROWID;
                CREATE INDEX gone_seq ON gone (seq);
                CREATE INDEX activity_file ON activity (file);
                CREATE INDEX night_start ON night (start, "end");
                DROP INDEX night_day;
                CREATE INDEX night_day ON night (day, nap, deleted);
                CREATE INDEX chunk_sums ON chunk (metric, hour, n, lo, hi, total) WHERE n > 0;
                """)
        }
        return migrator
    }

    // MARK: Small values that must survive a restart

    public func value(for key: String) throws -> String? {
        try database.read { try String.fetchOne($0, sql: "SELECT value FROM meta WHERE key = ?", arguments: [key]) }
    }

    /// Nil removes it.
    public func set(_ value: String?, for key: String) throws {
        try database.write { db in
            if let value {
                try db.execute(sql: "INSERT OR REPLACE INTO meta VALUES (?, ?)", arguments: [key, value])
            } else {
                try db.execute(sql: "DELETE FROM meta WHERE key = ?", arguments: [key])
            }
        }
    }

    // MARK: Telling screens

    /// Yields after each change to the data. Several changes may arrive as one.
    public func updates() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        listeners.withLock { $0[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            self?.listeners.withLock { $0[id] = nil }
        }
        return stream
    }

    func announce() {
        for listener in listeners.withLock({ Array($0.values) }) { listener.yield() }
    }
}
