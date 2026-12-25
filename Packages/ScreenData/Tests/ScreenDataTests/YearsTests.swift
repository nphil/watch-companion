import Foundation
import Testing
import WatchData
import WatchStore
@testable import ScreenData

/// The made-up three years.
struct YearsTests {
    @Test func holdThreeYearsAndLeaveTheLastDaysAlone() throws {
        let start = Date.now
        let years = try SampleTests.sample(.years)
        let made = Date.now.timeIntervalSince(start)
        print("years made in \(made) s")
        let normal = try SampleTests.sample(.normal)

        let held = try years.store.holdings()
        let first = try #require(held.first).daysSince1970
        #expect((1100...1130).contains(SampleTests.day - first))
        #expect((220...320).contains(held.activities))
        #expect(held.nights > 950)
        #expect((1050...1110).contains(held.days), "some days the watch lay in a drawer")

        let today = LocalDay(daysSince1970: SampleTests.day), before = LocalDay(daysSince1970: SampleTests.day - 27)
        // Intensity minutes are the one thing only the years add to them, for the trends.
        var days = try years.store.days(from: before, through: today)
        for i in days.indices { days[i].intensityMinutes = nil }
        #expect(try days == normal.store.days(from: before, through: today))
        let nights = try years.store.nights(from: before, through: today), same = try normal.store.nights(from: before, through: today)
        #expect(nights.map(\.start) == same.map(\.start) && nights.map(\.score) == same.map(\.score))
        let ways = try years.store.ways()
        #expect(ways.count > 150)
        #expect(ways.contains { abs($0.line[0].longitude + 119.59) < 0.2 } && ways.contains { abs($0.line[0].latitude - 44.34) < 0.2 })
        let newest = try years.store.activities(limit: 8), all = try years.store.activities(limit: 500)
        #expect(try newest == normal.store.activities(limit: 8))
        #expect(try years.store.recording(ofActivity: all.last!.id)?.track.count ?? 0 > 30, "an old one opens")
        #expect(try years.store.vo2Max(from: 0, to: .max).count > 60)
        #expect(try years.store.trainingLoad(weeks: 200, before: (SampleTests.day + 1) * 86400).count > 130)
    }
}
