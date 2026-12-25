import Foundation
import Testing
import WatchData
@testable import ScreenData

struct TrainingTests {
    static let day = 20809  // a Tuesday
    static let noon = day * 86400 + 43200

    static func date(_ daysBack: Int) -> Date { Date(timeIntervalSince1970: Double(noon - daysBack * 86400)) }

    static func page(_ metrics: TrainingMetrics) throws -> TrainingPage? {
        var report = WatchReport(utcOffset: 0)
        report.metrics = metrics
        return try pages([report]).training(now: Double(noon) / 60)
    }

    @Test func aRecoveryThatIsOverLeaves() throws {
        var metrics = TrainingMetrics()
        metrics.recovery = [RecoveryTime(start: Self.date(2), minutes: 24 * 60)]
        #expect(try Self.page(metrics) == nil)
        // Without an activity it counts from when it was measured.
        metrics.recovery = [RecoveryTime(start: Self.date(1), minutes: 48 * 60)]
        #expect(try Self.page(metrics)?.recovery == .init(left: 1440, end: Double(Self.noon) / 60 + 1440, share: 0.5))
    }

    @Test func weeksKeepTheirPlace() throws {
        var metrics = TrainingMetrics()
        // Monday of this week, Sunday of the last, and one of four weeks ago; no band.
        metrics.load = [(1, 300), (2, 200), (28, 100)].map { TrainingLoad(time: Self.date($0.0), acute: $0.1) }
        let load = try #require(try Self.page(metrics)?.load)
        #expect(load.weeks == [nil, nil, nil, 100, nil, nil, 200, 300])
        #expect(load.value == 300 && load.optimal == nil)
    }
}

extension TrainingTests {
    /// The watch gives its score several times a day, the later ones without the night's: the day keeps it.
    @Test func theDaysLastScoreKeepsWhatWasSaidBefore() throws {
        var metrics = TrainingMetrics()
        metrics.readiness = [
            TrainingReadiness(time: Self.date(1), score: 40),
            TrainingReadiness(time: Self.date(0).addingTimeInterval(-7200), score: 71, sleepScore: 82, weeklyHRVAverage: 58),
            TrainingReadiness(time: Self.date(0), score: 66, recoveryTime: 600),
        ]
        let page = try #require(try Self.page(metrics))
        #expect(page.readiness.map(\.day) == [Self.day - 1, Self.day])
        #expect(page.readiness.last == .init(day: Self.day, score: 66, sleepScore: 82, recovery: 600, variability: 58, usual: nil))
        #expect(page.headline == .readiness(66) && page.parts == nil)
    }

    @Test func aScoreFromBeforeTodayGivesWayToTheRecovery() throws {
        var metrics = TrainingMetrics()
        metrics.readiness = [TrainingReadiness(time: Self.date(2), score: 80)]
        metrics.recovery = [RecoveryTime(start: Self.date(0).addingTimeInterval(-3600), minutes: 120)]
        #expect(try Self.page(metrics)?.headline == .recovery(minutes: 60))
    }

    /// Goal days of this week and the run of days, which the unfinished day does not break.
    @Test func intensityMinutesAndGoalDays() throws {
        var report = WatchReport(utcOffset: 0)
        var monitoring = Monitoring()
        monitoring.utcOffset = 0
        monitoring.stepGoal = 1000
        // Tuesday (today, not reached yet), Monday, Sunday, Saturday (missed), Friday.
        for (back, steps) in [(0, 10), (1, 1500), (2, 1000), (3, 5), (4, 2000)] {
            let day = LocalDay(daysSince1970: Self.day - back)
            monitoring.totals.append(ActivityTotal(time: Self.date(back), day: day, activity: .walking, steps: steps,
                                                   distance: 0, activeCalories: 0))
            monitoring.intensityTotals.append(IntensityTotal(time: Self.date(back), day: day, moderate: 10, vigorous: back == 1 ? 5 : 0))
        }
        report.monitoring = monitoring
        let page = try #require(try pages([report]).training(now: Double(Self.noon) / 60))
        let intensity = try #require(page.intensity)
        #expect(intensity.this.days == [20, 10, nil, nil, nil, nil, nil])
        #expect(intensity.this.total == 30 && intensity.today == 10 && intensity.goal == 150)
        #expect(intensity.weeks[6].total == 30)  // Friday to Sunday
        #expect(page.steps == .init(reached: 1, streak: 2))
        #expect(page.headline == .intensity(30))
    }

    @Test func rangesCutFromTheEndAndKeepTheNewest() {
        let days = [1, 100, 500, 600]
        func shown(_ range: CourseRange, _ today: Int) -> [Int] { Array(range.slice(days, today: today) { $0 }) }
        #expect(shown(.months, 600) == [600] && shown(.year, 600) == [500, 600] && shown(.all, 600) == days)
        #expect(shown(.months, 900) == [600])  // old, but not empty
    }

    @Test func raceTimesAreWrittenAsClocks() {
        let words = Words(locale: Locale(identifier: "en_US"))
        #expect(words.raceTime(1471) == "24:31" && words.raceTime(6723) == "1:52:03")
    }
}
