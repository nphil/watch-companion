import Foundation
import GRDB
import PretendData
import Testing
import WatchData
@testable import WatchStore

@Suite struct HistoryTests {
    private func file(_ day: Int, _ lines: String..., offset: Int = 0) -> [UInt8] {
        Array((["pretend \(at(day, 0)) \(offset)"] + lines + [""]).joined(separator: "\n").utf8)
    }

    private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Int { unixMidnight + day * 86400 + hour * 3600 + minute * 60 }
    private func day(_ number: Int) -> LocalDay { LocalDay(daysSince1970: firstDay.daysSince1970 + number) }

    @Test func aSpanOfDaysAndNights() throws {
        let scratch = try Scratch(), store = scratch.store
        for number in [0, 1, 3, 9] {
            try store.importFile(file(number, "minute \(at(number, 10)) 60 \(100 * (number + 1))",
                                      "sleep \(at(number, 1)) \(at(number, 7)) \(70 + number)"), defaultUTCOffset: 0)
        }
        let days = try store.days(from: day(1), through: day(8))
        #expect(days.map(\.day) == [day(1), day(3)] && days.map(\.steps) == [200, 400])
        #expect(days[0] == (try store.day(day(1))))
        #expect(try store.nights(from: day(0), through: day(3)).map(\.score) == [70, 71, 73])
        #expect(try store.days(from: day(4), through: day(8)).isEmpty)
        let held = try store.holdings()
        #expect(held == Holdings(first: day(0), activities: 0, nights: 4, days: 4))
        let empty = try Scratch()
        #expect(try empty.store.holdings() == Holdings())
    }

    @Test func aMetricDayByDayOnTheWatchsClock() throws {
        let scratch = try Scratch(), store = scratch.store
        // Five hours behind: 3 o'clock UTC still belongs to the evening before.
        try store.importFile(file(1, "minute \(at(1, 3)) 50 10", "minute \(at(1, 6)) 60 20", "minute \(at(1, 6, 1)) 70 30",
                                  "minute \(at(2, 4)) 100 40", offset: -5 * 3600), defaultUTCOffset: 0)
        let ranges = try store.daily(.heartRate, from: day(0), through: day(5))
        #expect(ranges.map(\.day) == [day(0), day(1)])
        #expect(ranges[1].lowest == 60 && ranges[1].highest == 100 && ranges[1].count == 3 && abs(ranges[1].average - 76.67) < 0.01)
        #expect(try store.daily(.heartRate, from: day(1), through: day(1)).count == 1)
    }

    @Test func theWayOfAnActivityIsKept() throws {
        let scratch = try Scratch(), store = scratch.store
        try store.importFile(file(0, "hike \(at(0, 9)) 9000 110"), defaultUTCOffset: 0)
        try store.importFile(file(1, "workout \(at(1, 9)) 9000 110"), defaultUTCOffset: 0)
        let ways = try store.ways()
        #expect(ways.count == 1 && ways[0].sport == "hiking" && ways[0].start == at(0, 9))
        let line = ways[0].line
        #expect(line.count <= 302 && line.first == ActivityWay.Position(latitude: 38.57, longitude: -78.29))
        #expect(abs(line[line.count - 1].latitude - (38.57 + 8980.0 / 111_195)) < 1e-7)
        #expect(try store.way(ofActivity: ways[0].id) == line)
        #expect(try store.way(ofActivity: "act-1") == nil)
    }

    @Test func whatThePersonChangedStays() async throws {
        let scratch = try Scratch(), store = scratch.store
        try store.importFile(file(0, "hike \(at(0, 9)) 9000 110"), defaultUTCOffset: 0)
        try store.importFile(file(1, "workout \(at(1, 9)) 9000 110"), defaultUTCOffset: 0)
        let hike = "act-\(at(0, 9))", run = "act-\(at(1, 9))"
        let sent = try #require(try store.pending(.homeAssistant, limit: 9999).last?.number)
        try store.confirm(.homeAssistant, through: sent)
        try store.rename(activity: hike, to: "First snow")
        #expect(try store.activity(id: hike)?.name == "First snow")
        #expect(try store.pending(.homeAssistant, limit: 9).map(\.item) == [.activity(hike)], "the new name is news")
        try store.remove(activity: run)
        #expect(try store.activities(limit: 9).map(\.id) == [hike] && store.ways().count == 1)
        // Also after a new version of the app has read all files again.
        let again = try scratch.open(PretendReader(version: 2))
        try await again.readAgain()
        #expect(try again.activities(limit: 9).map(\.name) == ["First snow"])
        try again.rename(activity: hike, to: nil)
        #expect(try again.activity(id: hike)?.name == nil)
        #expect(try again.hasWays())
        try again.remove(activity: hike)
        #expect(try !again.hasWays(), "no map is offered with nothing on it")
        let bests = try await again.database.read { try Int.fetchOne($0, sql: "SELECT count(*) FROM effort") }
        #expect(bests == 0)
    }
}
