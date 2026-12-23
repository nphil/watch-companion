import Foundation
import GRDB
import WatchData

/// What screens read.
extension WatchStore {
    /// The samples with `from <= time < to`, oldest first.
    public func samples(_ metric: Metric, from: Int, to: Int) throws -> [Point] {
        try database.read { try Self.points($0, metric, from: from, to: to) }
    }

    static func points(_ db: Database, _ metric: Metric, from: Int, to: Int) throws -> [Point] {
        guard from < to else { return [] }
        var points: [Point] = []
        let rows = try Row.fetchCursor(db, sql: """
            SELECT hour, data FROM chunk WHERE metric = ? AND hour BETWEEN ? AND ? ORDER BY hour
            """, arguments: [metric.rawValue, from / 3600, (to - 1) / 3600])
        while let row = try rows.next() {
            points += Blob.points(row[1], hour: row[0]).filter { $0.time >= from && $0.time < to }
        }
        return points
    }

    /// `from..<to` in at most `count` equal slices, without the empty ones. Hours that lie in one slice are read
    /// from their stored sums.
    public func buckets(_ metric: Metric, from: Int, to: Int, count: Int) throws -> [Bucket] {
        guard from < to, count > 0 else { return [] }
        let width = (to - from + count - 1) / count
        var buckets: [Int: (low: Double, high: Double, sum: Double, count: Int)] = [:]
        func add(_ slice: Int, _ low: Double, _ high: Double, _ sum: Double, _ count: Int) {
            let old = buckets[slice] ?? (low, high, 0, 0)
            buckets[slice] = (min(old.low, low), max(old.high, high), old.sum + sum, old.count + count)
        }
        try database.read { db in
            let rows = try Row.fetchCursor(db, sql: """
                SELECT hour, n, lo, hi, total, CASE WHEN hour * 3600 >= ?2 AND hour * 3600 + 3599 < ?3
                    AND (hour * 3600 - ?2) / ?4 = (hour * 3600 + 3599 - ?2) / ?4 THEN NULL ELSE data END
                FROM chunk WHERE metric = ?1 AND hour BETWEEN ?2 / 3600 AND (?3 - 1) / 3600 AND n > 0
                """, arguments: [metric.rawValue, from, to, width])
            while let row = try rows.next() {
                let hour: Int = row[0]
                if let data: Data = row[5] {
                    for point in Blob.points(data, hour: hour) where point.time >= from && point.time < to {
                        add((point.time - from) / width, point.value, point.value, point.value, 1)
                    }
                } else {
                    add((hour * 3600 - from) / width, row[2], row[3], row[4], row[1])
                }
            }
        }
        return buckets.sorted { $0.key < $1.key }.map { slice, value in
            Bucket(start: from + slice * width, lowest: value.low, average: value.sum / Double(value.count),
                   highest: value.high, count: value.count)
        }
    }

    /// The newest sample.
    public func latest(_ metric: Metric) throws -> Point? {
        try database.read { db in
            try Row.fetchOne(db, sql: """
                SELECT hour, data FROM chunk WHERE metric = ? AND n > 0 ORDER BY hour DESC LIMIT 1
                """, arguments: [metric.rawValue]).flatMap { Blob.points($0[1], hour: $0[0]).last }
        }
    }

    public func day(_ day: LocalDay) throws -> DayRecord? {
        try database.read { db in
            try Row.fetchOne(db, sql: "SELECT * FROM day WHERE day = ?", arguments: [day.daysSince1970]).map { row in
                var record = DayRecord(
                    day: day, utcOffset: row["utc_offset"], asOf: row["asOf"], steps: row["steps"],
                    distance: row["distance"], activeCalories: row["activeCalories"],
                    totalCalories: row["totalCalories"], floors: row["floors"],
                    intensityMinutes: row["intensityMinutes"], restingHeartRate: row["restingHeartRate"],
                    stepGoal: row["stepGoal"])
                let hrv = DayRecord.HRV(
                    lastNight: row["hrvLastNight"], weeklyAverage: row["hrvWeek"], baselineLow: row["hrvLow"],
                    baselineHigh: row["hrvHigh"],
                    status: (row["hrvStatus"] as Int?).flatMap(HRVStatus.init(rawValue:)))
                if hrv != DayRecord.HRV() { record.hrv = hrv }
                return record
            }
        }
    }

    /// The night and naps that ended on a day, oldest first.
    public func nights(on day: LocalDay) throws -> [Night] {
        try nights(sql: "day = ? AND deleted = 0", arguments: [day.daysSince1970])
    }

    public func night(id: String) throws -> Night? {
        try nights(sql: "id = ? AND deleted = 0", arguments: [id]).first
    }

    private func nights(sql: String, arguments: StatementArguments) throws -> [Night] {
        try database.read { db in
            try Data.fetchAll(db, sql: "SELECT record FROM night WHERE \(sql) ORDER BY start", arguments: arguments)
                .map { try JSONDecoder().decode(Night.self, from: $0) }
        }
    }

    /// Newest first; pass the last one's `start` for the next page.
    public func activities(before: Int = .max, limit: Int) throws -> [ActivitySummary] {
        try database.read { db in
            try Data.fetchAll(db, sql: "SELECT record FROM activity WHERE start < ? ORDER BY start DESC LIMIT ?",
                              arguments: [before, limit])
                .map { try JSONDecoder().decode(ActivitySummary.self, from: $0) }
        }
    }

    public func activity(id: String) throws -> ActivitySummary? {
        try database.read { db in
            try Data.fetchOne(db, sql: "SELECT record FROM activity WHERE id = ?", arguments: [id])
                .map { try JSONDecoder().decode(ActivitySummary.self, from: $0) }
        }
    }

    /// The whole recording of a workout, read from the watch's file.
    public func recording(ofActivity id: String) throws -> Activity? {
        guard let row = try database.read({
            try Row.fetchOne($0, sql: """
                SELECT file.path, file.utc_offset FROM activity JOIN file ON file.key = activity.file WHERE activity.id = ?
                """, arguments: [id])
        }) else { return nil }
        let bytes = [UInt8](try Data(contentsOf: files.appending(path: row[0] as String)))
        return reader.read(bytes, defaultUTCOffset: row[1])?.activity
    }

    /// Nil when the watch never said a recovery time.
    public func recovery() throws -> Recovery? {
        try database.read { db in
            try Row.fetchOne(db, sql: "SELECT t, minutes FROM recovery ORDER BY t DESC LIMIT 1")
                .map { Recovery(measured: $0[0], minutes: $0[1]) }
        }
    }

    /// The local weeks of the `weeks` that end with the one `before` (UTC seconds, excluded) lies in, oldest first.
    /// A week without data is left out. The watch's own weekly load goes before an acute load of the same week.
    public func trainingLoad(weeks: Int, before: Int) throws -> [WeekLoad] {
        guard weeks > 0 else { return [] }
        return try database.read { db in
            let offset = try Int.fetchOne(db, sql: """
                SELECT coalesce((SELECT utc_offset FROM day ORDER BY day DESC LIMIT 1),
                    (SELECT utc_offset FROM file ORDER BY imported DESC LIMIT 1), 0)
                """) ?? 0
            // 1 January 1970 was a Thursday: day + 3 counts from a Monday.
            let last = (LocalDay(Date(timeIntervalSince1970: TimeInterval(before - 1)), utcOffset: offset)
                .daysSince1970 + 3) / 7
            var result: [WeekLoad] = []
            let rows = try Row.fetchCursor(db, sql: """
                SELECT (day + 3) / 7 AS week, load, low, high FROM training_load
                WHERE day >= ? AND day < ? AND t < ? ORDER BY week, weekly, t
                """, arguments: [(last - weeks + 1) * 7 - 3, (last + 1) * 7 - 3, before])
            while let row = try rows.next() {
                let low: Int? = row[2], high: Int? = row[3]
                let entry = WeekLoad(week: LocalDay(daysSince1970: (row[0] as Int) * 7 - 3), load: row[1],
                                     optimal: low.flatMap { low in high.map { low...$0 } })
                if result.last?.week == entry.week { result.removeLast() }
                result.append(entry)
            }
            return result
        }
    }

    /// VO2 max in ml/kg/min with `from <= time < to` (UTC seconds), oldest first, one value a local day at most. The
    /// value for cycling is another one: it is given only when the watch never said any other.
    public func vo2Max(from: Int, to: Int) throws -> [Point] {
        try database.read { db in
            try Row.fetchAll(db, sql: """
                SELECT t, value FROM vo2_max WHERE cycling = (SELECT min(cycling) FROM vo2_max)
                AND t >= ? AND t < ? ORDER BY t
                """, arguments: [from, to]).map { Point(time: $0[0], value: $0[1]) }
        }
    }

    /// The 10th to 90th percentile of the 28 days before `day`; nil with fewer than 14 of them.
    public func usualRange(_ value: DayValue, before day: LocalDay) throws -> ClosedRange<Double>? {
        let source = switch value {
        case .sleepMinutes, .sleepScore: "night WHERE nap = 0 AND deleted = 0 AND"
        default: "day WHERE"
        }
        let values = try database.read { db in
            try Double.fetchAll(db, sql: """
                SELECT max(\(value.rawValue)) AS v FROM \(source) day >= ?1 - 28 AND day < ?1
                GROUP BY day HAVING v IS NOT NULL ORDER BY v
                """, arguments: [day.daysSince1970])
        }
        guard values.count >= 14 else { return nil }
        func percentile(_ fraction: Double) -> Double {
            let at = fraction * Double(values.count - 1)
            let low = Int(at)
            return values[low] + (at - Double(low)) * (values[min(low + 1, values.count - 1)] - values[low])
        }
        return percentile(0.1)...percentile(0.9)
    }
}
