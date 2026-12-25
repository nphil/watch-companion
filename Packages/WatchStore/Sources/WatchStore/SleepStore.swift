import Foundation
import GRDB
import WatchData

/// When one night or nap was and how long was slept: all a calendar or a week of nights needs, without reading records.
public struct NightMark: Equatable, Sendable {
    /// The local day it ended on.
    public var day: LocalDay
    public var isNap: Bool
    /// UTC seconds.
    public var start: Int
    public var end: Int
    /// Local time minus UTC in seconds.
    public var utcOffset: Int
    public var asleepMinutes: Int

    public init(day: LocalDay, isNap: Bool, start: Int, end: Int, utcOffset: Int, asleepMinutes: Int) {
        (self.day, self.isNap, self.start, self.end) = (day, isNap, start, end)
        (self.utcOffset, self.asleepMinutes) = (utcOffset, asleepMinutes)
    }
}

/// What the watch thinks a person needs to sleep.
public struct SleepNeedRecord: Equatable, Sendable {
    /// UTC seconds of when the watch said it.
    public var time: Int
    public var usualMinutes: Int?
    public var tonightMinutes: Int?
}

extension WatchStore {
    /// Every night and nap, oldest first.
    public func nightMarks() throws -> [NightMark] {
        try database.read { db in
            try Row.fetchAll(db, sql: """
                SELECT day, nap, start, "end", sleepMinutes, json_extract(CAST(record AS TEXT), '$.utcOffset')
                FROM night WHERE deleted = 0 ORDER BY start
                """).map {
                NightMark(day: LocalDay(daysSince1970: $0[0]), isNap: $0[1], start: $0[2], end: $0[3], utcOffset: $0[5],
                          asleepMinutes: $0[4])
            }
        }
    }

    /// The last thing the watch said about the need, in `from..<to` (UTC seconds).
    public func sleepNeed(from: Int, to: Int) throws -> SleepNeedRecord? {
        try database.read { db in
            try Row.fetchOne(db, sql: """
                SELECT t, usual, tonight FROM sleep_need WHERE t >= ? AND t < ? ORDER BY t DESC LIMIT 1
                """, arguments: [from, to]).map { SleepNeedRecord(time: $0[0], usualMinutes: $0[1], tonightMinutes: $0[2]) }
        }
    }

    static func createSleepTables(_ db: Database) throws {
        try db.execute(sql: "CREATE TABLE sleep_need (t INTEGER PRIMARY KEY, usual INTEGER, tonight INTEGER)")
    }
}

extension Writer {
    /// Like the other training values: without change numbers, they go to no destination.
    func addSleepNeed(_ needs: [SleepNeed]) throws {
        for need in needs where need.usualMinutes != nil || need.tonightMinutes != nil {
            try db.execute(sql: "INSERT OR REPLACE INTO sleep_need VALUES (?, ?, ?)",
                           arguments: [Int(need.time.timeIntervalSince1970), need.usualMinutes, need.tonightMinutes])
        }
    }
}
