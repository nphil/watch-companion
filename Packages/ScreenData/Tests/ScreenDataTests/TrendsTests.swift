import Foundation
import Testing
import WatchData
import WatchStore
@testable import ScreenData

/// Months and years: the change rule, the values from a store, the lines.
struct TrendsTests {
    /// Normally distributed, the same every time.
    static func noise(_ random: inout Random) -> Double {
        (-2 * log(1 - random.next())).squareRoot() * cos(2 * .pi * random.next())
    }

    @Test func noiseAloneIsNoChange() {
        let changes = (0..<100).count { seed in
            var random = Random(seed: UInt64(seed + 1))
            let values = (0..<372).map { _ in 50 + Self.noise(&random) }
            return Change(recent: Array(values.suffix(7)), before: Array(values.dropLast(7)), floor: 0).isReal
        }
        #expect(changes <= 5)
    }

    @Test func aShiftOfOneUsualSpreadIsFoundWithinTwoWeeks() {
        let found = (0..<100).count { seed in
            var random = Random(seed: UInt64(seed + 1))
            var values = (0..<365).map { _ in 50 + Self.noise(&random) }
            return (1...14).contains { _ in
                values.append(51 + Self.noise(&random))
                let change = Change(recent: Array(values.suffix(7)), before: Array(values.suffix(372).dropLast(7)), floor: 0)
                return change.isReal
            }
        }
        #expect(found >= 95)
    }

    static func values(_ count: Int, _ value: (Int) -> Double = { 50 + Double($0 % 3) }) -> [TrendValue] {
        (0..<count).map { TrendValue(day: 20_000 + $0, value: value($0)) }
    }

    @Test func aUsualValueNeedsFourteenDays() throws {
        #expect(Pages.trend(.restingHeart, []) == nil)
        for count in [3, 13] {
            let trend = try #require(Pages.trend(.restingHeart, Self.values(count)))
            #expect(trend.usual == nil && trend.change == nil && !trend.isReal && trend.verdict == .neither, "\(count)")
            #expect(trend.series.count == count)
        }
        let trend = try #require(Pages.trend(.restingHeart, Self.values(14)))
        #expect(trend.usual != nil && !trend.isReal)
    }

    @Test func aRealChangeIsGoodOrBadByTheMeasure() throws {
        let higher = Self.values(100) { $0 >= 90 ? 60 : 50 + Double($0 % 3) }
        #expect(Pages.trend(.restingHeart, higher)?.verdict == .bad)
        #expect(Pages.trend(.hrv, higher)?.verdict == .good)
        let load = Pages.trend(.breathing, higher)
        #expect(load?.isReal == true && load?.verdict == .neither)
    }

    @Test func activitiesCountByTheWeek() throws {
        // An hour every Saturday, nothing else.
        let values = Self.values(100) { $0 % 7 == 2 ? 60 : 0 }
        let trend = try #require(Pages.trend(.activityTime, values))
        #expect(trend.value == 60 && trend.usual == 60 && !trend.isReal)
        #expect(trend.series.count == 15 && trend.series.last == .some(60))
    }

    @Test func monthsAndWeeks() {
        // 2024 was a leap year: January 1 is day 19723.
        let day = 19_723
        #expect(Days.month(day + 30) == day && Days.month(day + 31) == day + 31)
        #expect(Days.next(day + 31, .month) == day + 31 + 29 && Days.next(day, .month) == day + 31)
        #expect(Days.month(day - 1) == day - 31 && Days.monday(day + 8) == day + 7 && Days.monday(day + 6) == day)
    }

    /// A store with a resting heart rate and steps for these days only; each at 9 PM on a clock of its own.
    static func store(_ days: [(day: Int, offset: Int)]) throws -> Pages {
        var made = MadeHistory()
        for (day, offset) in days {
            var record = DayRecord(day: LocalDay(daysSince1970: day), utcOffset: offset, asOf: day * 86400 - offset + 86_000)
            record.restingHeartRate = 50
            record.steps = 1000 * (day % 10)
            record.stepGoal = 7500
            made.days.append(record)
        }
        // A run at 11 PM on its own clock, which is the next day in UTC.
        if let (day, offset) = days.last {
            var run = ActivitySummary(id: "a", sport: "running", start: day * 86400 + 23 * 3600 - offset, duration: 1800)
            run.distance = 5000
            made.activities.append(.init(summary: run, line: [], file: [], key: "a"))
        }
        let store = try WatchStore(folder: testFolder.appending(path: UUID().uuidString), reader: NoReader())
        try store.add(made, utcOffset: -18_000)
        return Pages(store: store, phoneOffset: -18_000)
    }

    struct NoReader: WatchReader {
        let version = 1
        func read(_ bytes: [UInt8], defaultUTCOffset: Int) -> WatchReport? { nil }
        func covers(_ longer: [UInt8], _ shorter: [UInt8]) -> Bool { false }
    }

    @Test func emptyAndThinStores() throws {
        let empty = try Self.store([])
        #expect(try empty.trends(now: 20_000 * 1440).isEmpty)
        #expect(try empty.trend(.steps, span: .all, ending: 20_000) == nil)
        let three = try Self.store([(20_000, -18_000), (20_001, -18_000), (20_003, 3600)])
        let trends = try three.trends(now: 20_003 * 1440 + 1300)
        #expect(trends.map(\.measure) == [.restingHeart, .steps, .activityTime, .activityDistance])
        #expect(trends.allSatisfy { $0.usual == nil })
    }

    @Test func linesKeepGapsAndLocalDays() throws {
        // Day 20000 to 20009, then nothing, then three days after a flight nine hours east.
        let pages = try Self.store((20_000..<20_010).map { ($0, -18_000) } + (20_020..<20_023).map { ($0, 14_400) })
        let line = try #require(try pages.trend(.steps, span: .month, ending: 20_022))
        #expect(line.step == .day && line.days == 19_993...20_022 && line.points.count == 30)
        #expect(line.points.first { $0.day == 20_015 }?.value == nil)
        #expect(line.points.last?.value == 2000 && line.goal == 7500)
        #expect(line.best == TrendDay(day: 20_009, value: 9000) && line.worst?.value == 0)
        #expect(line.nearest(to: 20_014.2)?.day == 20_009 && line.nearest(to: 20_019)?.day == 20_020)
        // The late run belongs to the day on the watch's clock.
        let runs = try #require(try pages.trend(.activityDistance, span: .month, ending: 20_022))
        #expect(runs.best == TrendDay(day: 20_022, value: 5000) && runs.worst == nil)
        let all = try #require(try pages.trend(.restingHeart, span: .all, ending: 20_022))
        #expect(all.step == .week && all.points.first?.day == Days.monday(20_000) && all.before == nil && all.average == 50)
    }

    @Test func theMadeUpYears() throws {
        let sample = try SampleTests.sample(.years), pages = sample.pages
        var start = Date.now
        let trends = try pages.trends(now: sample.now)
        print("headlines in \(Date.now.timeIntervalSince(start)) s")
        #expect(trends.map(\.measure) == TrendMeasure.allCases)
        #expect(trends.allSatisfy { $0.usual != nil && $0.series.count == 26 })
        for trend in trends {
            print(trend.measure, trend.value, trend.usual ?? 0, trend.verdict)
        }
        for measure in TrendMeasure.allCases {
            for span in TrendSpan.allCases {
                start = .now
                let line = try #require(try pages.trend(measure, span: span, ending: SampleTests.day))
                let took = Date.now.timeIntervalSince(start)
                if took > 0.04 { print("slow", measure, span, took) }
                #expect(line.points.contains { $0.value != nil } && line.average != nil && line.best != nil, "\(measure) \(span)")
            }
        }
        let sleep = try #require(try pages.trend(.sleep, span: .year, ending: SampleTests.day))
        #expect(abs((sleep.stages?.values.reduce(0, +) ?? 0) - 1) < 0.001 && sleep.points.count == 52 && sleep.before != nil)
        #expect((-180...60).contains(sleep.points.last?.lowest ?? 999))
        #expect(try pages.trend(.load, span: .month, ending: SampleTests.day)?.optimal != nil)
    }

    @Test func words() {
        let words = Words(locale: Locale(identifier: "en_US"))
        #expect(words.value(48, of: .restingHeart) == "48\u{A0}bpm")
        #expect(words.change(3, of: .restingHeart) == "+3\u{A0}bpm" && words.change(-12, of: .sleep) == "-12\u{A0}min")
        #expect(words.change(0.2, of: .restingHeart) == "0\u{A0}bpm")
        #expect(words.change(-61, of: .activityTime, spoken: true) == "down 1 hour 1 minute")
        #expect(words.value(1609.344, of: .activityDistance) == "1.0 mi")
    }
}
