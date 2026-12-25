import Foundation
import Testing
@testable import WatchStore
@testable import ScreenData

struct ActivityLogTests {
    static let names = Words(locale: Locale(identifier: "en_US")).monthNames

    /// A row `day` days since 1970, at `hour` on the watch's clock.
    static func row(_ day: Int, hour: Double = 12, sport: String = "hiking", name: String? = nil, offset: Int = 0) -> ActivityRow {
        let start = day * 86400 + Int(hour * 3600) - offset
        return ActivityRow(
            ActivitySummary(id: "act-\(start)", sport: sport, name: name, start: start, duration: 3600, distance: 5000, ascent: 100),
            offsets: ClockOffsets([], otherwise: offset))
    }

    // 19782 is 2024-02-29, 19783 March 1; 20088 is December 31, 2024.
    @Test func monthsEndWhereTheWatchsClockSays() {
        #expect(ActivityLog.month(of: 19_782) == (2024, 1))
        #expect(ActivityLog.month(of: 19_783) == (2024, 2))
        #expect(ActivityLog.month(of: 20_088) == (2024, 11))
        #expect(ActivityLog.month(of: 20_089) == (2025, 0))
        #expect(ActivityLog.month(of: 0) == (1970, 0))
        // Half an hour before midnight of New Year's Eve, ten hours behind UTC: the old year.
        let late = Self.row(20_088, hour: 23.5, offset: -36_000)
        let log = ActivityLog(rows: [Self.row(20_089), late], monthNames: Self.names)
        #expect(log.shown().months.map(\.id) == [2025 * 12, 2024 * 12 + 11])
    }

    @Test func sumsByMonthAndYear() throws {
        let log = ActivityLog(rows: [Self.row(19_783), Self.row(19_782, sport: "running"), Self.row(19_781)],
                              monthNames: Self.names)
        let shown = log.shown()
        #expect(shown.months.map(\.rows.count) == [1, 2])
        #expect(shown.months[1].total.time == 120 && shown.months[1].total.distance == 10_000 && shown.months[1].total.climb == 200)
        let year = try #require(shown.years.first)
        #expect(year.id == 2024 && year.total.count == 3 && year.months[1].total.count == 2)
        #expect(year.months[1].sports[.running]?.time == 60 && year.months[1].sports[.hiking]?.time == 60)
        #expect(log.sports == [.hiking, .running])
    }

    @Test func searchReadsWhatPeopleType() {
        let log = ActivityLog(rows: [
            Self.row(20_012, sport: "running"),  // October 2024
            Self.row(20_010, name: "Old Rag"),
            Self.row(19_782, sport: "cycling"),
        ], monthNames: Self.names)
        func found(_ search: String, _ sport: Doing? = nil) -> Int { log.shown(search: search, sport: sport).months.flatMap(\.rows).count }
        #expect(found("hike oct") == 1)
        #expect(found("2024 run") == 1)
        #expect(found("rag") == 1)
        #expect(found("ride february") == 1)
        #expect(found("2023") == 0)
        #expect(found("", .running) == 1)
        #expect(found("october", .cycling) == 0)
        #expect(log.shown(search: "zzz").years.isEmpty)
    }

    @Test func nothingIsNothing() {
        let log = ActivityLog(rows: [], monthNames: Self.names)
        #expect(log.count == 0 && log.sports.isEmpty && log.shown() == ActivityLog.Shown())
    }
}
