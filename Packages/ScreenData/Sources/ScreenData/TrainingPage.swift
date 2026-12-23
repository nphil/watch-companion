import Foundation
import WatchData
import WatchStore

/// When the person is ready again, how much was done and how fit that made them. Only what the watch gave.
public struct TrainingPage: Equatable, Sendable {
    public struct Recovery: Equatable, Sendable {
        /// Minutes left.
        public var left: Double
        /// On the watch's clock.
        public var end: Double
        /// 0 to 1, from the end of the activity before it.
        public var share: Double
    }

    public struct Load: Equatable, Sendable {
        public var value: Int
        /// The last eight weeks, this one last; nil where the watch gave none.
        public var weeks: [Int?]
        public var optimal: ClosedRange<Int>?
    }

    public struct Fitness: Equatable, Sendable {
        /// Days since 1970, oldest first. The last one counts now.
        public var course: [Value]
        public struct Value: Equatable, Sendable {
            public var day: Int
            public var value: Double
        }
        public var value: Double { course[course.count - 1].value }
    }

    public var recovery: Recovery?
    public var load: Load?
    public var fitness: Fitness?

    static let weeks = 8
}

extension Pages {
    /// `now` on the watch's clock. Nil when the watch gave nothing of it.
    public func training(now: Double) throws -> TrainingPage? {
        let offset = try offsetNow(), utc = Int(now) * 60 - offset
        var page = TrainingPage()
        if let recovery = try store.recovery(), recovery.end > utc {
            let before = try store.activities(limit: 1).first.map { $0.start + $0.duration } ?? recovery.measured
            let start = before > recovery.end - 4 * 86400 && before < utc ? before : min(recovery.measured, utc)
            page.recovery = TrainingPage.Recovery(
                left: Double(recovery.end - utc) / 60, end: Clock.minute(recovery.end, offset: offset),
                share: Double(utc - start) / Double(recovery.end - start))
        }
        let known = try store.trainingLoad(weeks: TrainingPage.weeks, before: utc)
        if let last = known.last {
            // Day 0 was a Thursday, weeks begin on Monday.
            let today = Clock.day(of: now), monday = today - (today + 3) % 7
            var weeks = [Int?](repeating: nil, count: TrainingPage.weeks)
            for week in known {
                let back = (monday - week.week.daysSince1970) / 7
                if weeks.indices.contains(TrainingPage.weeks - 1 - back) { weeks[TrainingPage.weeks - 1 - back] = week.load }
            }
            page.load = TrainingPage.Load(value: last.load, weeks: weeks, optimal: last.optimal)
        }
        let fitness = try store.vo2Max(from: utc - 365 * 86400, to: utc + 60)
        if !fitness.isEmpty {
            page.fitness = TrainingPage.Fitness(course: fitness.map {
                .init(day: Clock.day(of: Clock.minute($0.time, offset: offset)), value: $0.value)
            })
        }
        return page == TrainingPage() ? nil : page
    }
}
