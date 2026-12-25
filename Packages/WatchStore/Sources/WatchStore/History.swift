import Foundation
import GRDB
import WatchData

/// One metric over one local day.
public struct DayRange: Equatable, Sendable {
    public var day: LocalDay
    public var lowest: Double
    public var average: Double
    public var highest: Double
    /// How many readings it is made of.
    public var count: Int
}

/// Where an activity went, thinned for a map.
public struct ActivityWay: Equatable, Sendable, Identifiable {
    public struct Position: Equatable, Sendable {
        public var latitude: Double
        public var longitude: Double

        public init(latitude: Double, longitude: Double) { (self.latitude, self.longitude) = (latitude, longitude) }
    }

    /// The activity's.
    public var id: String
    public var sport: String
    /// UTC seconds.
    public var start: Int
    /// Two at least.
    public var line: [Position]

    public init(id: String, sport: String, start: Int, line: [Position]) {
        (self.id, self.sport, self.start, self.line) = (id, sport, start, line)
    }
}

/// How much there is.
public struct Holdings: Equatable, Sendable {
    /// The first local day with anything. Nil in an empty store.
    public var first: LocalDay?
    public var activities = 0
    /// Without naps.
    public var nights = 0
    public var days = 0

    public init(first: LocalDay? = nil, activities: Int = 0, nights: Int = 0, days: Int = 0) {
        (self.first, self.activities, self.nights, self.days) = (first, activities, nights, days)
    }
}

/// What pages about months and years read.
extension WatchStore {
    /// The days from `first` through `last` that something is known about, oldest first.
    public func days(from first: LocalDay, through last: LocalDay) throws -> [DayRecord] {
        try database.read { db in
            try Row.fetchAll(db, sql: "SELECT * FROM day WHERE day BETWEEN ? AND ? ORDER BY day",
                             arguments: [first.daysSince1970, last.daysSince1970]).map(Self.record)
        }
    }

    /// The nights and naps that ended on one of these days, oldest first.
    public func nights(from first: LocalDay, through last: LocalDay) throws -> [Night] {
        try nights(sql: "day BETWEEN ? AND ? AND deleted = 0", arguments: [first.daysSince1970, last.daysSince1970])
    }

    /// The days of a metric that is no running total, oldest first. An hour belongs to the local day it begins in.
    public func daily(_ metric: Metric, from first: LocalDay, through last: LocalDay) throws -> [DayRange] {
        try database.read { db in
            let offsets = try Dictionary(uniqueKeysWithValues: Row.fetchAll(db, sql: """
                SELECT day, utc_offset FROM day WHERE day BETWEEN ? AND ?
                """, arguments: [first.daysSince1970, last.daysSince1970]).map { ($0[0] as Int, $0[1] as Int) })
            var offset = try Int.fetchOne(db, sql: "SELECT utc_offset FROM day WHERE day <= ? ORDER BY day DESC LIMIT 1",
                                          arguments: [first.daysSince1970]) ?? offsets.min { $0.key < $1.key }?.value ?? 0
            var result: [DayRange] = []
            let rows = try Row.fetchCursor(db, sql: """
                SELECT hour, n, lo, hi, total FROM chunk INDEXED BY chunk_sums
                WHERE metric = ? AND hour BETWEEN ? AND ? AND n > 0 ORDER BY hour
                """, arguments: [metric.rawValue, first.daysSince1970 * 24 - 15, last.daysSince1970 * 24 + 39])
            while let row = try rows.next() {
                let start = (row[0] as Int) * 3600
                offset = offsets[(start + offset) / 86400] ?? offset
                let day = (start + offset) / 86400, count: Int = row[1], low: Double = row[2], high: Double = row[3], sum: Double = row[4]
                guard day >= first.daysSince1970, day <= last.daysSince1970 else { continue }
                if let old = result.last, old.day.daysSince1970 == day {
                    let whole = old.count + count
                    result[result.count - 1] = DayRange(
                        day: old.day, lowest: min(old.lowest, low), average: (old.average * Double(old.count) + sum) / Double(whole),
                        highest: max(old.highest, high), count: whole)
                } else {
                    result.append(DayRange(day: LocalDay(daysSince1970: day), lowest: low, average: sum / Double(count),
                                           highest: high, count: count))
                }
            }
            return result
        }
    }

    /// The ways of all activities that have one, the newest first.
    public func ways() throws -> [ActivityWay] {
        try database.read { db in
            try Row.fetchAll(db, sql: """
                SELECT activity.id, activity.start, activity.record, way.line FROM way JOIN activity ON activity.id = way.activity
                ORDER BY activity.start DESC
                """).map { row in
                ActivityWay(id: row[0], sport: try JSONDecoder().decode(ActivitySummary.self, from: row[2]).sport, start: row[1],
                            line: Self.positions(row[3]))
            }
        }
    }

    /// Whether any activity has a way, without reading one.
    public func hasWays() throws -> Bool {
        try database.read { try Bool.fetchOne($0, sql: "SELECT EXISTS(SELECT 1 FROM way)") ?? false }
    }

    public func way(ofActivity id: String) throws -> [ActivityWay.Position]? {
        try database.read { try Data.fetchOne($0, sql: "SELECT line FROM way WHERE activity = ?", arguments: [id]) }
            .map(Self.positions)
    }

    public func holdings() throws -> Holdings {
        try database.read { db in
            var held = Holdings()
            held.first = try Int.fetchOne(db, sql: """
                SELECT min(first) FROM (SELECT min(day) AS first FROM day UNION ALL SELECT min(day) FROM night WHERE deleted = 0
                UNION ALL SELECT min(start) / 86400 FROM activity)
                """).map { LocalDay(daysSince1970: $0) }
            held.activities = try Int.fetchOne(db, sql: "SELECT count(*) FROM activity") ?? 0
            held.nights = try Int.fetchOne(db, sql: "SELECT count(DISTINCT day) FROM night WHERE nap = 0 AND deleted = 0") ?? 0
            held.days = try Int.fetchOne(db, sql: "SELECT count(*) FROM day") ?? 0
            return held
        }
    }

    // MARK: Changed by the person

    /// Another name for an activity; nil brings the watch's own back. It stays however often the files are read again.
    public func rename(activity id: String, to name: String?) throws {
        try database.write { db in
            guard let data = try Data.fetchOne(db, sql: "SELECT record FROM activity WHERE id = ?", arguments: [id]) else { return }
            var summary = try JSONDecoder().decode(ActivitySummary.self, from: data)
            try db.execute(sql: """
                INSERT INTO edit (activity, own, name, removed) VALUES (?, ?, ?, 0)
                ON CONFLICT (activity) DO UPDATE SET name = excluded.name
                """, arguments: [id, summary.name, name])
            summary.name = try name ?? String.fetchOne(db, sql: "SELECT own FROM edit WHERE activity = ?", arguments: [id])
            var writer = try Writer(db, now: now())
            try db.execute(sql: "UPDATE activity SET record = ?, seq = ? WHERE id = ?",
                           arguments: [try JSONEncoder().encode(summary), writer.next(), id])
            try writer.finish()
        }
        announce()
    }

    /// Takes an activity out of everything that is shown, for good, and tells the destinations. The watch's file of it
    /// stays, so that nothing is lost.
    public func remove(activity id: String) throws {
        try database.write { db in
            try db.execute(sql: """
                INSERT INTO edit (activity, removed) VALUES (?, 1) ON CONFLICT (activity) DO UPDATE SET removed = 1
                """, arguments: [id])
            var writer = try Writer(db, now: now())
            try writer.removeActivity(id)
            try writer.finish()
        }
        announce()
    }

    // MARK: Packed

    /// Ten millionths of a degree are about a centimetre.
    static func pack(_ line: [ActivityWay.Position]) -> Data {
        var data = Data(capacity: line.count * 8)
        for place in line {
            for degrees in [place.latitude, place.longitude] {
                withUnsafeBytes(of: Int32((degrees * 1e7).rounded()).littleEndian) { data.append(contentsOf: $0) }
            }
        }
        return data
    }

    static func positions(_ data: Data) -> [ActivityWay.Position] {
        data.withUnsafeBytes { bytes in
            func degrees(_ at: Int) -> Double {
                Double(Int32(littleEndian: bytes.loadUnaligned(fromByteOffset: at, as: Int32.self))) / 1e7
            }
            return stride(from: 0, to: bytes.count, by: 8).map {
                ActivityWay.Position(latitude: degrees($0), longitude: degrees($0 + 4))
            }
        }
    }
}
