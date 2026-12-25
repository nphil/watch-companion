import GRDB
import WatchData

/// Reads for stretches of months and years: only the columns asked for, so that years stay fast.

/// The clock of one day record.
public struct DayClock: Equatable, Sendable {
    public var day: LocalDay
    public var utcOffset: Int
    /// The time of the newest total in the record, UTC seconds.
    public var asOf: Int
}

/// What a long stretch needs of one sleep.
public struct NightFacts: Equatable, Sendable {
    public var day: LocalDay
    public var start, end, utcOffset, asleepMinutes: Int
    public var score: Int?
    public var respiration, spo2: Double?
}

extension WatchStore {
    /// One value of each day record that has it, oldest first. Not the two of sleep, which are not in the record.
    public func values(_ value: DayValue, from: LocalDay, through: LocalDay) throws -> [(day: LocalDay, value: Double)] {
        try database.read { db in
            try Row.fetchAll(db, sql: """
                SELECT day, \(value.rawValue) FROM day WHERE day BETWEEN ? AND ? AND \(value.rawValue) IS NOT NULL ORDER BY day
                """, arguments: [from.daysSince1970, through.daysSince1970])
                .map { (LocalDay(daysSince1970: $0[0]), $0[1]) }
        }
    }

    /// Oldest first.
    public func clocks(from: LocalDay, through: LocalDay) throws -> [DayClock] {
        try database.read { db in
            try Row.fetchAll(db, sql: "SELECT day, utc_offset, asOf FROM day WHERE day BETWEEN ? AND ? ORDER BY day",
                             arguments: [from.daysSince1970, through.daysSince1970])
                .map { DayClock(day: LocalDay(daysSince1970: $0[0]), utcOffset: $0[1], asOf: $0[2]) }
        }
    }

    /// The main sleep (the longest that is no nap and has stages) of each day, oldest first.
    public func nightFacts(from: LocalDay, through: LocalDay) throws -> [NightFacts] {
        try database.read { db in
            var result: [NightFacts] = []
            let rows = try Row.fetchCursor(db, sql: """
                SELECT day, start, "end", sleepMinutes, sleepScore, json_extract(text, '$.utcOffset'),
                    json_extract(text, '$.averageRespiration'), json_extract(text, '$.averageSpO2')
                FROM (SELECT day, start, "end", sleepMinutes, sleepScore, CAST(record AS TEXT) AS text FROM night
                    WHERE day BETWEEN ? AND ? AND nap = 0 AND deleted = 0)
                WHERE json_array_length(text, '$.stages') > 0 ORDER BY day, "end" - start
                """, arguments: [from.daysSince1970, through.daysSince1970])
            while let row = try rows.next() {
                let night = NightFacts(day: LocalDay(daysSince1970: row[0]), start: row[1], end: row[2], utcOffset: row[5],
                                       asleepMinutes: row[3], score: row[4], respiration: row[6], spo2: row[7])
                // The longest of a day comes last.
                if result.last?.day == night.day { result[result.count - 1] = night } else { result.append(night) }
            }
            return result
        }
    }

    /// The time in each sleep stage (by `SleepLevel.rawValue`) over all sleeps that are no nap, in seconds.
    public func stageSeconds(from: LocalDay, through: LocalDay) throws -> [Int: Int] {
        try database.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT json_extract(stage.value, '$.level'),
                    sum(json_extract(stage.value, '$.end') - json_extract(stage.value, '$.start'))
                FROM night, json_each(CAST(night.record AS TEXT), '$.stages') AS stage
                WHERE night.day BETWEEN ? AND ? AND night.nap = 0 AND night.deleted = 0 GROUP BY 1
                """, arguments: [from.daysSince1970, through.daysSince1970])
            return Dictionary(uniqueKeysWithValues: rows.map { ($0[0] as Int, $0[1] as Int) })
        }
    }
}
