import Foundation
import GRDB
import WatchData

/// Who has what. A destination holds everything up to its position; whatever changed later is pending, also
/// something that was sent and then changed again.
extension WatchStore {
    /// The oldest changes the destination has not confirmed, in the order they happened.
    public func pending(_ destination: Destination, limit: Int) throws -> [Change] {
        try database.read { db in
            let after = try Self.cursor(db, destination)
            let rows = try Row.fetchAll(db, sql: """
                SELECT seq, 0 AS kind, metric AS a, hour AS b, NULL AS id FROM chunk WHERE seq > ?1
                UNION ALL SELECT seq, 1, day, NULL, NULL FROM day WHERE seq > ?1
                UNION ALL SELECT seq, 2, NULL, NULL, id FROM night WHERE seq > ?1
                UNION ALL SELECT seq, 3, NULL, NULL, id FROM activity WHERE seq > ?1
                UNION ALL SELECT seq, 3, NULL, NULL, activity FROM gone WHERE seq > ?1
                ORDER BY seq LIMIT ?2
                """, arguments: [after, limit])
            return rows.compactMap { row in
                let item: Change.Item? = switch row[1] as Int {
                case 0: Metric(rawValue: row[2]).map { .samples($0, hour: row[3]) }
                case 1: .day(LocalDay(daysSince1970: row[2]))
                case 2: .night(row[4])
                default: .activity(row[4])
                }
                return item.map { Change(number: row[0], item: $0) }
            }
        }
    }

    /// The destination has everything up to and including change `number`.
    public func confirm(_ destination: Destination, through number: Int) throws {
        try database.write {
            try $0.execute(sql: """
                INSERT INTO cursor VALUES (?, ?) ON CONFLICT (destination) DO UPDATE SET seq = max(seq, excluded.seq)
                """, arguments: [destination.rawValue, number])
        }
    }

    public func confirmed(_ destination: Destination) throws -> Int {
        try database.read { try Self.cursor($0, destination) }
    }

    /// Everything is pending again: the destination is a new one.
    public func reset(_ destination: Destination) throws {
        try database.write {
            try $0.execute(sql: "DELETE FROM cursor WHERE destination = ?", arguments: [destination.rawValue])
        }
    }

    /// Everything that changed after change `number` is pending again. Never moves the position forward.
    public func rewind(_ destination: Destination, to number: Int) throws {
        try database.write {
            try $0.execute(sql: "UPDATE cursor SET seq = min(seq, ?) WHERE destination = ?",
                           arguments: [number, destination.rawValue])
        }
    }

    private static func cursor(_ db: Database, _ destination: Destination) throws -> Int {
        try Int.fetchOne(db, sql: "SELECT seq FROM cursor WHERE destination = ?",
                         arguments: [destination.rawValue]) ?? 0
    }

    /// The stored hours of a metric within `hours`, also those that lost all their samples.
    public func chunks(_ metric: Metric, hours: ClosedRange<Int>) throws -> [Chunk] {
        try database.read { db in
            try Row.fetchAll(db, sql: """
                SELECT hour, data, removed FROM chunk WHERE metric = ? AND hour BETWEEN ? AND ? ORDER BY hour
                """, arguments: [metric.rawValue, hours.lowerBound, hours.upperBound]).map {
                Chunk(metric: metric, hour: $0[0], points: Blob.points($0[1], hour: $0[0]), removedAt: $0[2])
            }
        }
    }

    /// What the watch has shown it reports, in the words of Home Assistant.
    public func capabilities() throws -> Set<String> {
        try database.read { db in
            var found: Set<String> = []
            // One probe per metric stops at its first hour; asking for all metrics at once reads every hour.
            for metric in Metric.allCases where metric != .utcOffset {
                if try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM chunk WHERE metric = ? AND n > 0)",
                                     arguments: [metric.rawValue]) == true {
                    found.insert(metric.name)
                }
            }
            let checks = [
                ("resting_hr", "day WHERE restingHeartRate IS NOT NULL"),
                ("total_kcal", "day WHERE totalCalories IS NOT NULL"),
                ("step_goal", "day WHERE stepGoal IS NOT NULL"),
                ("hrv", "day WHERE hrvLastNight IS NOT NULL"),
                ("sleep", "night WHERE deleted = 0"),
                ("activities", "activity"),
            ]
            for (name, source) in checks
            where try Bool.fetchOne(db, sql: "SELECT EXISTS(SELECT 1 FROM \(source))") == true {
                found.insert(name)
            }
            return found
        }
    }
}
