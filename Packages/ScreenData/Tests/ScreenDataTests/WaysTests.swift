import Foundation
import Testing
import WatchStore
@testable import ScreenData

struct WaysTests {
    /// Noon of a day, in minutes since 1970.
    static func walk(_ id: Int, day: Int, latitude: Double = 38.57, longitude: Double = -78.29, minutes: Int = 60) throws
        -> WaysPage.Walk {
        let json = #"{"id":"\#(id)","sport":"hiking","start":\#(day * 86400 + 43200 + id),"duration":\#(minutes * 60)}"#
        let summary = try JSONDecoder().decode(ActivitySummary.self, from: Data(json.utf8))
        // A kilometre or so to the east.
        let line = (0...10).map { Place(latitude: latitude, longitude: longitude + Double($0) * 0.0012) }
        return WaysPage.Walk(row: ActivityRow(summary, offsets: ClockOffsets([], otherwise: 0)), line: line)
    }

    static let december2020 = 18610, january2022 = 18995

    @Test func yearsAreWholeAndMonthsAddUp() throws {
        let page = WaysPage([try Self.walk(2, day: Self.january2022, minutes: 30), try Self.walk(1, day: Self.december2020),
                             try Self.walk(3, day: Self.january2022, minutes: 40)])
        #expect(page.firstYear == 2020 && page.years == 3)
        #expect(page.ways.map(\.month) == [11, 24, 24])
        #expect(page.months[11] == 60 && page.months[24] == 70 && page.months.reduce(0, +) == 130)
    }

    @Test func aTouchFindsTheNewestFirstAndOnlyWhatIsShown() throws {
        let page = WaysPage([try Self.walk(1, day: Self.december2020), try Self.walk(2, day: Self.january2022),
                             try Self.walk(3, day: Self.january2022, latitude: 38.573)])
        let spot = Place(latitude: 38.5701, longitude: -78.286)
        #expect(page.near(spot, within: 30, months: 0...35).map(\.id) == ["2", "1"])
        #expect(page.near(spot, within: 30, months: 0...23).map(\.id) == ["1"])
        // 330 m north of the two, on the third.
        #expect(page.near(Place(latitude: 38.573, longitude: -78.286), within: 30, months: 0...35).map(\.id) == ["3"])
    }

    @Test func onlyTheThirdTimeAlongAWayIsStronger() throws {
        let page = WaysPage([try Self.walk(1, day: 19000), try Self.walk(2, day: 19001), try Self.walk(3, day: 19002),
                             try Self.walk(4, day: 19003, latitude: 38.6)])
        #expect(page.ways.map { !$0.again.isEmpty } == [false, false, true, false])
        #expect(page.ways[2].again.first?.first == page.ways[2].line.first)
    }

    @Test func oneWeekFarAwayDoesNotMoveTheMap() throws {
        let page = WaysPage([try Self.walk(1, day: 19000), try Self.walk(2, day: 19001, latitude: 38.62),
                             try Self.walk(3, day: 19002), try Self.walk(4, day: 19003, latitude: 48.86, longitude: 2.29)])
        let home = try #require(page.home), all = try #require(page.all)
        #expect(home.north < 39 && home.east < -78 && home.north >= 38.62)
        #expect(all.north > 48 && all.east > 2)
    }
}
