import Foundation
import Testing
import WatchData
import WatchStore
@testable import ScreenData

/// The change rule, the calendar, and a small store for the tests of months and years.
struct TrendsTests {
    /// Normally distributed, the same every time.
    static func noise(_ random: inout Random) -> Double {
        (-2 * log(1 - random.next())).squareRoot() * cos(2 * .pi * random.next())
    }

    static func isReal(_ recent: [Double], after before: [Double]) -> Bool {
        let change = Change(recent: recent, before: before, floor: 0)
        return abs(recent.reduce(0, +) / Double(recent.count) - change.usual) > change.reach
    }

    @Test func noiseAloneIsNoChange() {
        let changes = (0..<100).count { seed in
            var random = Random(seed: UInt64(seed + 1))
            let values = (0..<372).map { _ in 50 + Self.noise(&random) }
            return Self.isReal(Array(values.suffix(7)), after: Array(values.dropLast(7)))
        }
        #expect(changes <= 5)
    }

    @Test func aShiftOfOneUsualSpreadIsFoundWithinTwoWeeks() {
        let found = (0..<100).count { seed in
            var random = Random(seed: UInt64(seed + 1))
            var values = (0..<365).map { _ in 50 + Self.noise(&random) }
            return (1...14).contains { _ in
                values.append(51 + Self.noise(&random))
                return Self.isReal(Array(values.suffix(7)), after: Array(values.suffix(372).dropLast(7)))
            }
        }
        #expect(found >= 95)
    }

    @Test func monthsAndWeeks() {
        // 2024 was a leap year: January 1 is day 19723.
        let day = 19_723
        #expect(Days.month(day + 30) == day && Days.month(day + 31) == day + 31)
        #expect(Days.nextMonth(day + 31) == day + 31 + 29 && Days.nextMonth(day) == day + 31)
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

    @Test func theDaysAreTheWatchsOwn() throws {
        // Ten days, a gap, then three days after a flight nine hours east.
        let pages = try Self.store((20_000..<20_010).map { ($0, -18_000) } + (20_020..<20_023).map { ($0, 14_400) })
        let history = try #require(try pages.trendHistory(now: 20_022 * 1440 + 1400))
        #expect(history.days == 20_000...20_022 && history.isShort)
        #expect(history.courses.map(\.measure) == [.restingHeart, .steps, .activityTime, .activityDistance])
        // The late run belongs to the day on the watch's clock.
        let runs = try #require(history.courses.last)
        #expect(runs.average(20_022...20_022)?.value == 5000 && runs.average(20_000...20_021)?.value == nil)
    }
}
