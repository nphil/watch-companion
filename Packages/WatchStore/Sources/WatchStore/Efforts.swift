import Foundation
import GRDB
import WatchData

/// What a recording is proud of, worked out when it comes in: no page reads recordings for it.
public struct BestEffort: Equatable, Sendable {
    public enum Kind: Int, CaseIterable, Sendable {
        /// The highest point, in metres.
        case highest = 1
        /// The rest: the fewest seconds over a distance of a run, pauses counted.
        case mile, fiveK, tenK, halfMarathon, marathon

        /// Metres of the stretch; nil for the highest point.
        public var metres: Double? {
            switch self {
            case .highest: nil
            case .mile: 1609.344
            case .fiveK: 5000
            case .tenK: 10000
            case .halfMarathon: 21097.5
            case .marathon: 42195
            }
        }

        /// Metres a second, a little above the fastest anybody has run it: what is faster was the watch losing its way.
        var fastest: Double {
            switch self {
            case .highest, .mile: 7.4
            case .fiveK: 6.8
            case .tenK: 6.5
            case .halfMarathon: 6.2
            case .marathon: 5.9
            }
        }
    }

    public var activity: String
    public var kind: Kind
    public var value: Double
}

extension WatchStore {
    /// The bests of every activity that is shown.
    public func bestEfforts() throws -> [BestEffort] {
        try database.read { db in
            try Row.fetchAll(db, sql: "SELECT activity, kind, value FROM effort JOIN activity ON activity.id = effort.activity")
                .compactMap { row in
                    BestEffort.Kind(rawValue: row[1]).map { BestEffort(activity: row[0], kind: $0, value: row[2]) }
                }
        }
    }

    static func effortTable(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("efforts") { db in
            try db.execute(sql: """
                CREATE TABLE effort (activity TEXT, kind INTEGER, value REAL NOT NULL, PRIMARY KEY (activity, kind)) WITHOUT ROWID
                """)
        }
    }

    /// The seconds of the fastest stretch of each length. Once through the points: the start of the window only
    /// ever moves forwards. A stretch ends where the distance goes backwards or leaps, as a lost position does.
    static func fastestStretches(_ track: Track) -> [BestEffort.Kind: Double] {
        var times: [Double] = [], distances: [Double] = []
        var best: [BestEffort.Kind: Double] = [:]
        func search() {
            defer { (times, distances) = ([], []) }
            for kind in BestEffort.Kind.allCases {
                guard let length = kind.metres, let first = distances.first, let last = distances.last,
                      last - first >= length else { continue }
                var start = 0
                for end in distances.indices where distances[end] - first >= length {
                    let from = distances[end] - length
                    while distances[start + 1] <= from { start += 1 }
                    // The moment the window began lies between two points.
                    let share = (from - distances[start]) / (distances[start + 1] - distances[start])
                    let seconds = times[end] - times[start] - share * (times[start + 1] - times[start])
                    if seconds >= length / kind.fastest, seconds < best[kind] ?? .infinity { best[kind] = seconds }
                }
            }
        }
        for i in 0..<track.count {
            guard let distance = track.distance(at: i) else { continue }
            let time = track.time(at: i).timeIntervalSince1970
            if let before = distances.last {
                // Twelve metres a second is a sprint; the twenty more are what a position may wander.
                if distance < before || distance - before > 12 * (time - times[times.count - 1]) + 20 { search() }
            }
            times.append(time)
            distances.append(distance)
        }
        search()
        return best
    }
}

extension Writer {
    func keepEfforts(_ track: Track?, of summary: ActivitySummary) throws {
        guard let track else { return }
        var values = summary.sport == "running" ? WatchStore.fastestStretches(track) : [:]
        var highest: Double?
        for i in 0..<track.count {
            guard let altitude = track.altitude(at: i), altitude > -500, altitude < 8900 else { continue }
            highest = max(highest ?? altitude, altitude)
        }
        values[.highest] = highest
        try db.execute(sql: "DELETE FROM effort WHERE activity = ?", arguments: [summary.id])
        for (kind, value) in values {
            try db.execute(sql: "INSERT INTO effort VALUES (?, ?, ?)", arguments: [summary.id, kind.rawValue, value])
        }
    }
}
