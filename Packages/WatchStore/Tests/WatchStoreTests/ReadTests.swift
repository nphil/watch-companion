import Foundation
import PretendData
import Testing
import WatchData
@testable import WatchStore

/// The reads and positions the other tests pass by.
struct MoreReadTests {
    static func workout(_ start: Int) -> [UInt8] {
        Array("pretend \(start) 0\nworkout \(start) 120 150\n".utf8)
    }

    @Test func activitiesAreListedPagedAndReadBack() throws {
        let scratch = try Scratch(), store = scratch.store
        try store.importFile(Self.workout(unixMidnight), defaultUTCOffset: 0)
        try store.importFile(Self.workout(unixMidnight + 86400), defaultUTCOffset: 0)

        let newest = try store.activities(limit: 1)
        #expect(newest.map(\.start) == [unixMidnight + 86400])
        let older = try #require(try store.activities(before: newest[0].start, limit: 5).first)
        #expect(older.start == unixMidnight && older.sport == "running" && older.duration == 120)
        #expect(try store.activity(id: older.id) == older)

        let recording = try #require(try store.recording(ofActivity: older.id))
        #expect(recording.sessions.map(\.sport) == [.running])
        #expect((0..<recording.track.count).map { recording.track.heartRate(at: $0) } == [150, 152, 154, 150, 152, 154])
        #expect(recording.track.time(at: 0) == Date(timeIntervalSince1970: Double(unixMidnight)))

        #expect(try store.activity(id: "act-0") == nil)
        #expect(try store.recording(ofActivity: "act-0") == nil)
    }

    @Test func aDestinationCanStartAgainOrGoBack() throws {
        let scratch = try Scratch(), store = scratch.store
        try store.importFile(monitoring(morning(5)), defaultUTCOffset: 0)
        let all = try store.pending(.homeAssistant, limit: 100)
        try store.confirm(.homeAssistant, through: all.last!.number)
        #expect(try store.confirmed(.homeAssistant) == all.last!.number)

        try store.rewind(.homeAssistant, to: all[0].number)
        #expect(try store.pending(.homeAssistant, limit: 100) == Array(all.dropFirst()))
        // Never forward.
        try store.rewind(.homeAssistant, to: all.last!.number)
        #expect(try store.confirmed(.homeAssistant) == all[0].number)

        try store.reset(.homeAssistant)
        #expect(try store.pending(.homeAssistant, limit: 100) == all)
    }

    @Test func whatTheWatchHasShownItReports() throws {
        let scratch = try Scratch(), store = scratch.store
        #expect(try store.capabilities().isEmpty)
        try store.importFile(monitoring(morning(5)), defaultUTCOffset: 0)
        try store.importFile(NightTests.sleepFile(), defaultUTCOffset: 0)
        try store.importFile(Self.workout(unixMidnight), defaultUTCOffset: 0)
        #expect(try store.capabilities() == ["heart_rate", "steps_day", "sleep", "activities"])
    }

    @Test func smallValuesSurviveAndTheFilesCanBeShared() throws {
        let scratch = try Scratch(), bytes = monitoring(morning(5))
        try scratch.store.importFile(bytes, defaultUTCOffset: 0)
        try scratch.store.set("a", for: "name")
        let reopened = try scratch.open()
        #expect(try reopened.value(for: "name") == "a")
        try reopened.set(nil, for: "name")
        #expect(try reopened.value(for: "name") == nil)
        #expect(try reopened.fileURLs().map { [UInt8](try Data(contentsOf: $0)) } == [bytes])
    }

    @Test func everyDayValueHasAUsualRange() throws {
        let scratch = try Scratch(), store = scratch.store
        for night in 0..<14 {
            let start = unixMidnight + night * 86400 + 3600
            try store.importFile(Array("pretend \(start) 0\nsleep \(start) \(start + 25200) \(70 + night)\n".utf8),
                                 defaultUTCOffset: 0)
        }
        let after = LocalDay(daysSince1970: firstDay.daysSince1970 + 14)
        #expect(try store.usualRange(.sleepMinutes, before: after) == 420...420)
        let score = try #require(try store.usualRange(.sleepScore, before: after))
        #expect(abs(score.lowerBound - 71.3) < 0.001 && abs(score.upperBound - 81.7) < 0.001)
        for value in [DayValue.steps, .distance, .activeCalories, .totalCalories, .floors, .intensityMinutes,
                      .restingHeartRate, .hrvLastNight] {
            #expect(try store.usualRange(value, before: after) == nil)
        }
    }
}
