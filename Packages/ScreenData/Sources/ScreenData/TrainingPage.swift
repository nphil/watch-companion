import Foundation
import WatchData
import WatchStore

/// How ready the person is, how much was done and how fit that made them. Only what the watch gave.
public struct TrainingPage: Equatable, Sendable {
    /// One day of the watch's own readiness score, 0 to 100, with what went into it.
    public struct Reading: Equatable, Sendable {
        public var day: Int
        public var score: Int
        public var sleepScore: Int?
        /// Minutes of recovery left then.
        public var recovery: Int?
        /// Milliseconds, the seven day average.
        public var variability: Double?
        public var usual: ClosedRange<Double>?
    }

    public struct Recovery: Equatable, Sendable {
        /// Minutes left.
        public var left: Double
        /// On the watch's clock.
        public var end: Double
        /// 0 to 1, from the end of the activity before it.
        public var share: Double
    }

    /// Last night and the week's heart rate variability, for a watch without a readiness score.
    public struct Parts: Equatable, Sendable {
        public var sleepScore: Int?
        public var variability: Double?
        public var usual: ClosedRange<Double>?
    }

    public struct Load: Equatable, Sendable {
        public var value: Int
        /// The last eight weeks, this one last; nil where the watch gave none.
        public var weeks: [Int?]
        public var optimal: ClosedRange<Int>?
        /// The load of the last weeks, and the last days' against it.
        public var chronic: Int?
        public var ratio: Double?
        /// The Monday of the first week.
        public var start: Int
    }

    public struct Intensity: Equatable, Sendable {
        public struct Week: Equatable, Sendable {
            public var monday: Int
            /// Monday to Sunday; nil where nothing is known or the day is still to come.
            public var days: [Int?]
            public var total: Int? { days.allSatisfy { $0 == nil } ? nil : days.reduce(0) { $0 + ($1 ?? 0) } }
        }
        /// The last eight weeks, this one last.
        public var weeks: [Week]
        public var goal: Int
        public var today: Int
        public var this: Week { weeks[weeks.count - 1] }
    }

    public struct Steps: Equatable, Sendable {
        /// Days of this week on which the step goal was reached.
        public var reached: Int
        /// Days in a row.
        public var streak: Int
    }

    public struct Fitness: Equatable, Sendable {
        public struct Value: Equatable, Sendable {
            /// Days since 1970.
            public var day: Int
            public var value: Double
        }
        /// Oldest first. The last one counts now.
        public var course: [Value]
        public var age: Int?
        public var value: Double { course[course.count - 1].value }
    }

    public var today = 0
    /// One a day, oldest first.
    public var readiness: [Reading] = []
    public var recovery: Recovery?
    public var parts: Parts?
    public var load: Load?
    public var intensity: Intensity?
    public var steps: Steps?
    public var fitness: Fitness?
    public var races: RaceTimes?

    static let weeks = 8
    /// The goal the health authorities give a week; the watch's files hold none of their own.
    static let intensityGoal = 150

    /// What the page says in a row that opens it.
    public enum Headline: Equatable, Sendable {
        case readiness(Int), recovery(minutes: Double), load(Int), fitness(Double), intensity(Int)
    }

    /// Nil when there is nothing but last night.
    public var headline: Headline? {
        if let reading = readiness.last, reading.day == today { return .readiness(reading.score) }
        if let recovery { return .recovery(minutes: recovery.left) }
        if let load { return .load(load.value) }
        if let fitness { return .fitness(fitness.value) }
        if let reading = readiness.last { return .readiness(reading.score) }
        if let intensity, let total = intensity.this.total { return .intensity(total) }
        return nil
    }
}

/// How far back the courses of a page go.
public enum CourseRange: CaseIterable, Sendable {
    case months, year, all

    private var days: Int? {
        switch self {
        case .months: 92
        case .year: 365
        case .all: nil
        }
    }

    /// The part of a course that is shown. `values` are one a day, oldest first.
    public func slice<T>(_ values: [T], today: Int, day: (T) -> Int) -> ArraySlice<T> {
        guard let days else { return values[...] }
        // The newest is kept however old it is, so that a course never comes out empty.
        let first = values.firstIndex { day($0) > today - days } ?? max(values.count - 1, 0)
        return values[first...]
    }
}

extension Words {
    /// "24:31", "1:52:03".
    public func raceTime(_ seconds: Int) -> String {
        let h = seconds / 3600, m = seconds / 60 % 60, s = seconds % 60
        let tail = "\(s < 10 ? "0" : "")\(s)"
        return h > 0 ? "\(h):\(m < 10 ? "0" : "")\(m):\(tail)" : "\(m):\(tail)"
    }
}

extension Pages {
    /// `now` on the watch's clock. Nil when the watch gave nothing of it.
    public func training(now: Double) throws -> TrainingPage? {
        let offset = try offsetNow(), utc = Int(now) * 60 - offset
        var page = TrainingPage()
        page.today = Clock.day(of: now)
        // Day 0 was a Thursday, weeks begin on Monday.
        let today = page.today, monday = today - (today + 3) % 7
        page.readiness = try store.readiness().filter { $0.day.daysSince1970 <= today }.map {
            TrainingPage.Reading(day: $0.day.daysSince1970, score: $0.score, sleepScore: $0.sleepScore,
                                 recovery: $0.recoveryMinutes, variability: $0.variability, usual: $0.usual)
        }
        if let recovery = try store.recovery(), recovery.end > utc {
            let before = try store.activities(limit: 1).first.map { $0.start + $0.duration } ?? recovery.measured
            let start = before > recovery.end - 4 * 86400 && before < utc ? before : min(recovery.measured, utc)
            page.recovery = TrainingPage.Recovery(
                left: Double(recovery.end - utc) / 60, end: Clock.minute(recovery.end, offset: offset),
                share: Double(utc - start) / Double(recovery.end - start))
        }
        // For today's reading what is left now counts: two numbers for one thing would only confuse.
        if let last = page.readiness.indices.last, page.readiness[last].day == today, page.readiness[last].recovery != nil {
            page.readiness[last].recovery = page.recovery.map { Int($0.left.rounded()) } ?? 0
        }
        page.load = try trainingLoad(utc: utc, monday: monday)
        let recent = try store.days(from: LocalDay(daysSince1970: monday - 7 * (TrainingPage.weeks - 1)),
                                    through: LocalDay(daysSince1970: today))
        page.intensity = intensity(recent, monday: monday, today: today)
        page.steps = try steps(recent, monday: monday, today: today)
        let fitness = try store.vo2Max(from: 0, to: utc + 60)
        if !fitness.isEmpty {
            page.fitness = TrainingPage.Fitness(course: fitness.map {
                .init(day: Clock.day(of: Clock.minute($0.time, offset: offset)), value: $0.value)
            }, age: try store.fitnessAge())
        }
        page.races = try store.raceTimes()
        // Last night and the usual range stand in only where the watch gives no score of its own.
        if page.readiness.isEmpty { page.parts = try parts(recent, today: today) }
        // Step goals alone have no row to open the page with; Today shows the steps already.
        return page.headline == nil ? nil : page
    }

    private func trainingLoad(utc: Int, monday: Int) throws -> TrainingPage.Load? {
        let known = try store.trainingLoad(weeks: TrainingPage.weeks, before: utc)
        let ratio = try store.loadRatio()
        guard let last = known.last else { return nil }
        var weeks = [Int?](repeating: nil, count: TrainingPage.weeks)
        for week in known {
            let index = TrainingPage.weeks - 1 - (monday - week.week.daysSince1970) / 7
            if weeks.indices.contains(index) { weeks[index] = week.load }
        }
        return TrainingPage.Load(value: last.load, weeks: weeks, optimal: last.optimal, chronic: ratio?.chronic,
                                 ratio: ratio?.ratio, start: monday - 7 * (TrainingPage.weeks - 1))
    }

    private func intensity(_ days: [DayRecord], monday: Int, today: Int) -> TrainingPage.Intensity? {
        var weeks = (0..<TrainingPage.weeks).map {
            TrainingPage.Intensity.Week(monday: monday - 7 * (TrainingPage.weeks - 1 - $0), days: .init(repeating: nil, count: 7))
        }
        for record in days {
            guard let minutes = record.intensityMinutes else { continue }
            let since = record.day.daysSince1970 - weeks[0].monday
            guard since >= 0, since / 7 < weeks.count else { continue }
            weeks[since / 7].days[since % 7] = minutes
        }
        guard weeks.contains(where: { $0.total != nil }) else { return nil }
        let now = weeks[weeks.count - 1].days[today - monday] ?? 0
        return TrainingPage.Intensity(weeks: weeks, goal: TrainingPage.intensityGoal, today: now)
    }

    private func steps(_ days: [DayRecord], monday: Int, today: Int) throws -> TrainingPage.Steps? {
        let week = days.filter { $0.day.daysSince1970 >= monday }
        guard days.contains(where: { $0.stepGoal != nil }) else { return nil }
        let reached = week.filter { record in record.stepGoal.map { $0 > 0 && (record.steps ?? 0) >= $0 } ?? false }
        return TrainingPage.Steps(reached: reached.count,
                                  streak: try store.stepStreak(through: LocalDay(daysSince1970: today)))
    }

    private func parts(_ days: [DayRecord], today: Int) throws -> TrainingPage.Parts? {
        let night = try store.nights(on: LocalDay(daysSince1970: today)).last { !$0.isNap }
        let hrv = days.last { $0.day.daysSince1970 >= today - 1 && $0.hrv != nil }?.hrv
        let low = hrv?.baselineLow, high = hrv?.baselineHigh
        let parts = TrainingPage.Parts(
            sleepScore: night?.score, variability: (hrv?.weeklyAverage ?? hrv?.lastNight).map(Double.init),
            usual: low.flatMap { low in high.flatMap { low <= $0 ? Double(low)...Double($0) : nil } })
        return parts.sleepScore == nil && parts.variability == nil ? nil : parts
    }
}
