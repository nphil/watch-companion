import Foundation
import GRDB
import WatchData

/// Long ago of a watch that is made up, as it would have ended up in the store. Nothing is worked out from readings,
/// which is why years take a moment instead of a minute; so it is for looking around only, and for days that
/// hold nothing yet.
public struct MadeHistory: Sendable {
    public struct Outing: Sendable {
        public var summary: ActivitySummary
        /// Its line for a map; empty for what stayed indoors.
        public var line: [ActivityWay.Position]
        /// The piece the reader makes its recording from, and under which key.
        public var file: [UInt8], key: String

        public init(summary: ActivitySummary, line: [ActivityWay.Position], file: [UInt8], key: String) {
            (self.summary, self.line, self.file, self.key) = (summary, line, file, key)
        }
    }

    public var days: [DayRecord] = []
    public var nights: [Night] = []
    /// Oldest first for each metric.
    public var readings: [Metric: [Point]] = [:]
    public var activities: [Outing] = []
    public var load: [WeekLoad] = []
    public var vo2Max: [Point] = []

    public init() {}
}

extension WatchStore {
    /// `utcOffset` in seconds, the same all along.
    public func add(_ made: MadeHistory, utcOffset: Int) throws {
        try database.write { db in
            var writer = try Writer(db, now: now())
            let day = try db.cachedStatement(sql: "INSERT INTO day VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)")
            for record in made.days {
                let hrv = record.hrv
                try day.execute(arguments: [
                    record.day.daysSince1970, record.utcOffset, record.asOf, record.steps, record.distance,
                    record.activeCalories, record.totalCalories, record.floors, record.intensityMinutes,
                    record.restingHeartRate, record.stepGoal, hrv?.lastNight, hrv?.weeklyAverage, hrv?.baselineLow,
                    hrv?.baselineHigh, hrv?.status?.rawValue, writer.next(),
                ])
            }
            let night = try db.cachedStatement(sql: "INSERT INTO night VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)")
            let encoder = JSONEncoder()
            for value in made.nights {
                try night.execute(arguments: [
                    value.id, value.start, value.end, value.day.daysSince1970, value.isNap, false, value.score,
                    value.asleepMinutes, try encoder.encode(value), writer.next(),
                ])
            }
            let chunk = try db.cachedStatement(sql: "INSERT INTO chunk VALUES (?, ?, ?, 0, ?, ?, ?, ?, ?)")
            for (metric, points) in made.readings {
                var from = 0
                while from < points.count {
                    let hour = points[from].time / 3600
                    var values: [(second: Int, value: Float)] = []
                    var low = Double.infinity, high = -Double.infinity, total = 0.0
                    while from < points.count, points[from].time / 3600 == hour {
                        let point = points[from]
                        values.append((point.time % 3600, Float(point.value)))
                        (low, high, total) = (min(low, point.value), max(high, point.value), total + point.value)
                        from += 1
                    }
                    try chunk.execute(arguments: [metric.rawValue, hour, writer.next(), values.count, low, high, total,
                                                  Blob.data(values)])
                }
            }
            for outing in made.activities {
                let summary = outing.summary, path = "\(outing.key).bin"
                try Data(outing.file).write(to: files.appending(path: path))
                try db.execute(sql: """
                    INSERT INTO file (key, path, size, damaged, reader, store, utc_offset, imported)
                    VALUES (?, ?, ?, 0, ?, ?, ?, ?)
                    """, arguments: [outing.key, path, outing.file.count, reader.version, Self.version, utcOffset, now()])
                try db.execute(sql: "INSERT INTO activity VALUES (?, ?, ?, ?, ?)",
                               arguments: [summary.id, summary.start, outing.key, try encoder.encode(summary), writer.next()])
                if !outing.line.isEmpty {
                    try db.execute(sql: "INSERT INTO way VALUES (?, ?)", arguments: [summary.id, Self.pack(outing.line)])
                }
            }
            for week in made.load {
                let monday = week.week.daysSince1970
                try db.execute(sql: "INSERT INTO training_load VALUES (?, 1, ?, ?, ?, ?)",
                               arguments: [monday + 6, (monday + 6) * 86400 + 72000 - utcOffset, week.load,
                                           week.optimal?.lowerBound, week.optimal?.upperBound])
            }
            for point in made.vo2Max {
                try db.execute(sql: "INSERT INTO vo2_max VALUES (0, ?, ?, ?)",
                               arguments: [(point.time + utcOffset) / 86400, point.time, point.value])
            }
            try writer.finish()
        }
        announce()
    }
}

extension DayRecord {
    public init(day: LocalDay, utcOffset: Int, asOf: Int) {
        (self.day, self.utcOffset, self.asOf) = (day, utcOffset, asOf)
    }
}

extension Night {
    /// A night that is no nap.
    public init(start: Int, end: Int, utcOffset: Int) {
        (id, isNap, self.start, self.end, self.utcOffset) = ("night-\(start)", false, start, end, utcOffset)
    }
}

extension Night.Stage {
    public init(start: Int, end: Int, level: SleepLevel) {
        (self.start, self.end, self.level) = (start, end, level.rawValue)
    }
}

extension ActivitySummary {
    public init(id: String, sport: String, start: Int, duration: Int) {
        (self.id, self.sport, self.start, self.duration) = (id, sport, start, duration)
    }
}
