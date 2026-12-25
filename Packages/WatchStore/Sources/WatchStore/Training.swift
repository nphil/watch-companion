import Foundation
import GRDB
import WatchData

/// The watch's readiness of one local day: the last score it gave, with what went into it as far as it says.
public struct ReadinessDay: Equatable, Sendable {
    public var day: LocalDay
    /// 0 to 100.
    public var score: Int
    public var sleepScore: Int?
    /// Minutes of recovery left when the score was given.
    public var recoveryMinutes: Int?
    /// The seven day average in milliseconds.
    public var variability: Double?
    /// The person's usual range of it on that day.
    public var usual: ClosedRange<Double>?

    public init(day: LocalDay, score: Int, sleepScore: Int? = nil, recoveryMinutes: Int? = nil,
                variability: Double? = nil, usual: ClosedRange<Double>? = nil) {
        self.day = day
        self.score = score
        self.sleepScore = sleepScore
        self.recoveryMinutes = recoveryMinutes
        self.variability = variability
        self.usual = usual
    }
}

/// The load of the last days against that of the last weeks, as the watch last said.
public struct LoadRatio: Equatable, Sendable {
    public var acute: Int?
    public var chronic: Int?
    public var ratio: Double?
}

/// The times the watch thought possible, in seconds.
public struct RaceTimes: Equatable, Sendable {
    public var fiveKilometres: Int?
    public var tenKilometres: Int?
    public var halfMarathon: Int?
    public var marathon: Int?

    public init(fiveKilometres: Int? = nil, tenKilometres: Int? = nil, halfMarathon: Int? = nil, marathon: Int? = nil) {
        (self.fiveKilometres, self.tenKilometres) = (fiveKilometres, tenKilometres)
        (self.halfMarathon, self.marathon) = (halfMarathon, marathon)
    }
}

extension WatchStore {
    static func registerReadiness(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("readiness") { db in
            try db.execute(sql: """
                CREATE TABLE readiness (day INTEGER PRIMARY KEY, t INTEGER NOT NULL, score INTEGER NOT NULL,
                    sleep INTEGER, recovery INTEGER, hrv REAL);
                CREATE TABLE load_ratio (day INTEGER PRIMARY KEY, t INTEGER NOT NULL, acute INTEGER, chronic INTEGER,
                    ratio REAL);
                CREATE TABLE race (day INTEGER PRIMARY KEY, t INTEGER NOT NULL, five INTEGER, ten INTEGER,
                    half INTEGER, marathon INTEGER);
                CREATE TABLE fitness_age (day INTEGER PRIMARY KEY, t INTEGER NOT NULL, years INTEGER NOT NULL);
                """)
        }
    }

    /// One a day, oldest first. The usual range comes from the night's heart rate variability of that day.
    public func readiness() throws -> [ReadinessDay] {
        try database.read { db in
            try Row.fetchAll(db, sql: """
                SELECT readiness.day, score, sleep, recovery, hrv, hrvLow, hrvHigh FROM readiness
                LEFT JOIN day ON day.day = readiness.day ORDER BY readiness.day
                """).map { row in
                let low: Double? = row[5], high: Double? = row[6]
                return ReadinessDay(day: LocalDay(daysSince1970: row[0]), score: row[1], sleepScore: row[2],
                                    recoveryMinutes: row[3], variability: row[4],
                                    usual: low.flatMap { low in high.flatMap { low <= $0 ? low...$0 : nil } })
            }
        }
    }

    public func loadRatio() throws -> LoadRatio? {
        try database.read { db in
            try Row.fetchOne(db, sql: "SELECT acute, chronic, ratio FROM load_ratio ORDER BY day DESC LIMIT 1")
                .map { LoadRatio(acute: $0[0], chronic: $0[1], ratio: $0[2]) }
        }
    }

    public func raceTimes() throws -> RaceTimes? {
        try database.read { db in
            try Row.fetchOne(db, sql: "SELECT five, ten, half, marathon FROM race ORDER BY day DESC LIMIT 1")
                .map { RaceTimes(fiveKilometres: $0[0], tenKilometres: $0[1], halfMarathon: $0[2], marathon: $0[3]) }
        }
    }

    public func fitnessAge() throws -> Int? {
        try database.read { try Int.fetchOne($0, sql: "SELECT years FROM fitness_age ORDER BY day DESC LIMIT 1") }
    }

    /// Days in a row, up to `day`, on which the step goal was reached. A day still to be finished does not end it.
    public func stepStreak(through day: LocalDay) throws -> Int {
        try database.read { db in
            let rows = try Row.fetchCursor(db, sql: "SELECT day, steps, stepGoal FROM day WHERE day <= ? ORDER BY day DESC",
                                           arguments: [day.daysSince1970])
            var expected = day.daysSince1970, streak = 0
            while let row = try rows.next() {
                let at: Int = row[0], steps: Int? = row[1], goal: Int? = row[2]
                let isReached = goal.map { $0 > 0 && (steps ?? 0) >= $0 } ?? false
                if at == day.daysSince1970 && !isReached {
                    expected -= 1
                    continue
                }
                guard at == expected, isReached else { break }
                (streak, expected) = (streak + 1, expected - 1)
            }
            return streak
        }
    }
}

extension Writer {
    /// The last value of each local day wins; what it leaves open is filled from an earlier one of that day, in whatever
    /// order the files come: a history is read newest first.
    func addReadiness(_ metrics: TrainingMetrics, offset: Int) throws {
        func row(_ time: Date) -> (day: Int, t: Int) {
            (LocalDay(time, utcOffset: offset).daysSince1970, Int(time.timeIntervalSince1970))
        }
        for value in metrics.readiness {
            guard let score = value.score, (0...100).contains(score) else { continue }
            let at = row(value.time)
            try db.execute(sql: """
                INSERT INTO readiness VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT (day) DO UPDATE SET
                t = max(excluded.t, t), score = iif(excluded.t >= t, excluded.score, score),
                sleep = iif(excluded.t >= t, coalesce(excluded.sleep, sleep), coalesce(sleep, excluded.sleep)),
                recovery = iif(excluded.t >= t, coalesce(excluded.recovery, recovery), coalesce(recovery, excluded.recovery)),
                hrv = iif(excluded.t >= t, coalesce(excluded.hrv, hrv), coalesce(hrv, excluded.hrv))
                """, arguments: [at.day, at.t, score, value.sleepScore, value.recoveryTime, value.weeklyHRVAverage])
        }
        for value in metrics.load where value.chronic != nil || value.acuteChronicRatio != nil {
            let at = row(value.time)
            try db.execute(sql: """
                INSERT INTO load_ratio VALUES (?, ?, ?, ?, ?) ON CONFLICT (day) DO UPDATE SET
                t = excluded.t, acute = excluded.acute, chronic = excluded.chronic, ratio = excluded.ratio
                WHERE excluded.t >= load_ratio.t
                """, arguments: [at.day, at.t, value.acute, value.chronic, value.acuteChronicRatio])
        }
        for value in metrics.racePredictions {
            let at = row(value.time)
            try db.execute(sql: """
                INSERT INTO race VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT (day) DO UPDATE SET
                t = excluded.t, five = excluded.five, ten = excluded.ten, half = excluded.half,
                marathon = excluded.marathon WHERE excluded.t >= race.t
                """, arguments: [at.day, at.t, value.fiveKilometres, value.tenKilometres, value.halfMarathon, value.marathon])
        }
        for value in metrics.vo2Max {
            guard let years = value.fitnessAge, years > 0 else { continue }
            let at = row(value.time)
            try db.execute(sql: """
                INSERT INTO fitness_age VALUES (?, ?, ?) ON CONFLICT (day) DO UPDATE SET
                t = excluded.t, years = excluded.years WHERE excluded.t >= fitness_age.t
                """, arguments: [at.day, at.t, years])
        }
    }
}
