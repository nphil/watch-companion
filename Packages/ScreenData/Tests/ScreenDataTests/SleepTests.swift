import Foundation
import Testing
import WatchData
import WatchStore
@testable import ScreenData

struct SleepTests {
    /// A mark of a night: local times in minutes from the midnight of `day`.
    private func mark(_ day: Int, _ from: Int, _ to: Int, offset: Int = 0, isNap: Bool = false) -> NightMark {
        let start = day * 86400 + from * 60 - offset
        return NightMark(day: LocalDay(daysSince1970: day), isNap: isNap, start: start, end: start + (to - from) * 60,
                         utcOffset: offset, asleepMinutes: to - from)
    }

    @Test func napsCountForTheDayButAreNoNight() throws {
        let history = SleepHistory([mark(100, -60, 360), mark(100, 800, 830, isNap: true)])
        let day = try #require(history.days[100])
        #expect(day.night == -60...360 && day.asleep == 420)
        #expect(day.naps == [800...830] && day.total == 450)
    }

    /// Bedtimes on both sides of midnight, and nights slept by another clock, are the same habit.
    @Test func regularityOverMidnightAndTimeZones() throws {
        let marks = [(-20, 0), (10, 0), (-10, 3600), (20, -5 * 3600), (0, 7200)].enumerated().map { i, night in
            mark(100 + i, night.0, 420, offset: night.1)
        }
        let regular = try #require(SleepRegularity(SleepHistory(marks), upTo: 104))
        #expect(regular.bedtime == 0 && regular.wake == 420)
        #expect(regular.bedtimeSpread == 12 && regular.wakeSpread == 0)
        #expect(SleepRegularity(SleepHistory(Array(marks.prefix(4))), upTo: 104) == nil)
    }

    @Test func theSampleNightHasItsParts() throws {
        let sample = try SampleTests.sample(.normal), pages = sample.pages, day = SampleTests.day
        let history = try pages.sleepHistory()
        func page(_ day: Int, isNewest: Bool = false) throws -> SleepPage {
            try pages.sleep(on: day, history: history, isNewest: isNewest) { Ring() }
        }
        let today = try page(day, isNewest: true)
        #expect(today.night?.parts.count == 8)
        #expect(today.night?.strips.map(\.kind) == SleepStrip.Kind.allCases)
        #expect((today.night?.strips.first { $0.kind == .energy }?.change ?? 0) > 0)
        #expect(today.need == 490 && today.nextNeed == 505 && today.usualNeed == 480)
        #expect(today.debt != nil)
        #expect(today.variability?.status == .balanced && today.variability?.band == 52...71)
        #expect(today.variability?.line.compactMap(\.self).count == 28)

        // The nap of yesterday belongs to yesterday.
        let yesterday = try page(day - 1)
        #expect(yesterday.naps.count == 1 && today.naps.isEmpty)
        #expect(Clock.ofDay(yesterday.naps[0].lowerBound) == 13 * 60 + 10)
        #expect(yesterday.asleep == (yesterday.night?.slept.asleep ?? 0) + 30)
        // Far back there is still a night, and before the first there is nothing.
        #expect(try page(day - 20).night != nil)
        #expect(try page(day - 40).night == nil)
    }

    @Test func debtNeedsFiveNights() throws {
        let sample = try SampleTests.sample(.fresh), pages = sample.pages
        let page = try pages.sleep(on: SampleTests.day, history: try pages.sleepHistory(), isNewest: true) { Ring() }
        #expect(page.night == nil && page.debt == nil && page.variability == nil)
    }
}
