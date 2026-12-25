import Foundation
import GRDB
import PretendData
import Testing
import WatchData
@testable import WatchStore

/// `PretendReader`, or what the first store made of the same pieces.
struct TrainingReader: WatchReader {
    var version = 1
    /// False reads as the first store did: no training values, and nothing from a recording but its summary.
    var learned = true
    var workouts = true

    func read(_ bytes: [UInt8], defaultUTCOffset: Int) -> WatchReport? {
        guard var report = PretendReader().read(bytes, defaultUTCOffset: defaultUTCOffset) else { return nil }
        if !learned {
            report.metrics = nil
            report.activity?.track = Track()
        }
        if !workouts { report.activity = nil }
        return report
    }

    func covers(_ longer: [UInt8], _ shorter: [UInt8]) -> Bool { longer.starts(with: shorter) }
}

private func file(_ lines: [String], created: Int) -> [UInt8] {
    Array((["pretend \(created) 0"] + lines + [""]).joined(separator: "\n").utf8)
}

/// Seconds of a day counted from `firstDay`, a Sunday.
private func at(_ day: Int, _ hour: Int = 12) -> Int { unixMidnight + day * 86400 + hour * 3600 }

struct TrainingValueTests {
    @Test func nothingIsKnownWithoutAWatchSayingIt() throws {
        let scratch = try Scratch(), store = scratch.store
        #expect(try store.recovery() == nil)
        #expect(try store.trainingLoad(weeks: 8, before: at(0)).isEmpty)
        #expect(try store.vo2Max(from: 0, to: .max).isEmpty)
    }

    @Test func theNewestRecoveryCountsAlsoWhenItEnded() throws {
        let scratch = try Scratch(), store = scratch.store
        try store.importFile(file(["recovery \(at(0)) 90"], created: at(0)), defaultUTCOffset: 0)
        try store.importFile(file(["recovery \(at(-3)) 600"], created: at(1)), defaultUTCOffset: 0)
        let recovery = try #require(try store.recovery())
        #expect(recovery == Recovery(measured: at(0), minutes: 90) && recovery.end == at(0) + 5400)
    }

    @Test func oneLoadAWeekWithItsBand() throws {
        let scratch = try Scratch(), store = scratch.store
        try store.importFile(file([
            "acute \(at(-18)) 100",
            "week \(at(-6, 0)) 200 150 300", "week \(at(-1)) 250 160 320", "acute \(at(0)) 999",
            "acute \(at(1, 10)) 300", "acute \(at(1, 12)) 310",
        ], created: at(1)), defaultUTCOffset: 0)
        func monday(_ day: Int) -> LocalDay { LocalDay(daysSince1970: firstDay.daysSince1970 + day) }
        let third = WeekLoad(week: monday(-20), load: 100), fifth = WeekLoad(week: monday(-6), load: 250,
                                                                               optimal: 160...320)
        let sixth = WeekLoad(week: monday(1), load: 310)

        #expect(try store.trainingLoad(weeks: 8, before: at(1, 13)) == [third, fifth, sixth])
        #expect(try store.trainingLoad(weeks: 2, before: at(1, 13)) == [fifth, sixth])
        // Excluded: at the Monday's midnight the week before is the last one.
        #expect(try store.trainingLoad(weeks: 2, before: at(1, 0)) == [fifth])
    }

    @Test func oneVO2MaxADayAndCyclingApart() throws {
        let scratch = try Scratch(), store = scratch.store
        try store.importFile(file(["vo2 \(at(-9, 8)) 45 1", "vo2 \(at(-9, 9)) 46 1", "vo2 \(at(-9, 10)) 60 2",
                                   "vo2 \(at(0)) 47 1"], created: at(0)), defaultUTCOffset: 0)
        #expect(try store.vo2Max(from: 0, to: at(1)) == [Point(time: at(-9, 9), value: 46),
                                                         Point(time: at(0), value: 47)])
        #expect(try store.vo2Max(from: at(-5), to: at(1)).map(\.value) == [47])
    }
}

/// "<time> <score> <sleep score or -> <weekly variability or ->"; it also says how much sleep is needed, unless told not to.
private struct ReadinessReader: WatchReader {
    var version = 1
    var saysNeed = true

    func covers(_ longer: [UInt8], _ shorter: [UInt8]) -> Bool { false }

    func read(_ bytes: [UInt8], defaultUTCOffset: Int) -> WatchReport? {
        let words = String(decoding: bytes, as: UTF8.self).split(separator: " ")
        guard let time = Double(words[0]).map(Date.init(timeIntervalSince1970:)) else { return nil }
        var report = WatchReport(key: String(words[0])), metrics = TrainingMetrics()
        metrics.readiness = [TrainingReadiness(time: time, score: Int(words[1]), sleepScore: Int(words[2]), weeklyHRVAverage: Double(words[3]))]
        if saysNeed { metrics.sleepNeed = [SleepNeed(time: time, usualMinutes: 480, tonightMinutes: 500)] }
        report.metrics = metrics
        return report
    }
}

struct ReadinessTests {
    @Test func aDaysReadingsAddUpInAnyOrder() throws {
        let files = ["\(at(0, 7)) 60 81 45", "\(at(0, 9)) 70 - 46", "\(at(0, 18)) 40 - -"].map { Array($0.utf8) }
        for order in [files, files.reversed()] {
            let scratch = try Scratch(reader: ReadinessReader())
            _ = try scratch.store.importFiles(order, defaultUTCOffset: 0)
            #expect(try scratch.store.readiness() == [ReadinessDay(day: firstDay, score: 40, sleepScore: 81, variability: 46)])
        }
    }

    @Test func whatANewerReaderNoLongerSaysIsGone() async throws {
        let scratch = try Scratch(reader: ReadinessReader())
        try scratch.store.importFile(Array("\(at(0, 7)) 60 81 45".utf8), defaultUTCOffset: 0)
        #expect(try scratch.store.sleepNeed(from: 0, to: .max)?.tonightMinutes == 500)
        let store = try scratch.open(ReadinessReader(version: 2, saysNeed: false))
        try await store.readAgain()
        #expect(try store.sleepNeed(from: 0, to: .max) == nil && store.readiness().count == 1)
    }
}

struct WorkoutHeartRateTests {
    let hour = unixMidnight / 3600 + 10
    let workout = file(["workout \(at(0, 10)) 300 150"], created: at(0, 10))

    @Test func theRecordingFillsOnlyWhatTheAllDayDataLacks() async throws {
        let scratch = try Scratch(), store = scratch.store
        try store.importFile(workout, defaultUTCOffset: 0)
        #expect(try store.samples(.heartRate, from: 0, to: .max / 2)
            == (0..<5).map { Point(time: at(0, 10) + $0 * 60, value: 152) })
        let sent = try store.pending(.homeAssistant, limit: 100)
        #expect(sent.contains { $0.item == .samples(.heartRate, hour: hour) })
        try store.confirm(.homeAssistant, through: sent.last!.number)

        // The all-day data comes later, for two of those minutes.
        try store.importFile(monitoring([Minute(at: 36090, heart: 100, steps: 0),
                                         Minute(at: 36120, heart: 101, steps: 0)]), defaultUTCOffset: 0)
        let expected = [(0, 152.0), (90, 100), (120, 101), (180, 152), (240, 152)]
            .map { Point(time: at(0, 10) + $0.0, value: $0.1) }
        #expect(try store.samples(.heartRate, from: 0, to: .max / 2) == expected)
        let chunk = try #require(try store.chunks(.heartRate, hours: hour...hour).first)
        #expect(chunk.removedAt > sent.last!.number)
        #expect(try store.pending(.homeAssistant, limit: 100).contains { $0.item == .samples(.heartRate, hour: hour) })

        let all = try store.pending(.homeAssistant, limit: 100)
        try store.confirm(.homeAssistant, through: all.last!.number)
        try await scratch.open(TrainingReader(version: 2)).readAgain()
        #expect(try store.samples(.heartRate, from: 0, to: .max / 2) == expected)
        #expect(try store.pending(.homeAssistant, limit: 100).isEmpty)
    }

    @Test func theMinutesVanishWithTheirActivity() async throws {
        let scratch = try Scratch(), store = scratch.store
        try store.importFile(monitoring([Minute(at: 36060, heart: 100, steps: 0)]), defaultUTCOffset: 0)
        try store.importFile(workout, defaultUTCOffset: 0)
        #expect(try store.samples(.heartRate, from: 0, to: .max / 2).count == 5)
        let sent = try store.pending(.homeAssistant, limit: 100)
        try store.confirm(.homeAssistant, through: sent.last!.number)

        let newer = try scratch.open(TrainingReader(version: 2, workouts: false))
        try await newer.readAgain()
        #expect(try newer.activities(limit: 10).isEmpty && !newer.hasWays())
        #expect(try newer.samples(.heartRate, from: 0, to: .max / 2) == [Point(time: at(0, 10) + 60, value: 100)])
        let chunk = try #require(try newer.chunks(.heartRate, hours: hour...hour).first)
        #expect(chunk.removedAt > sent.last!.number)
        #expect(try newer.pending(.homeAssistant, limit: 100).map(\.item)
            == [.samples(.heartRate, hour: hour), .activity("act-\(at(0, 10))")])
    }
}

struct UpgradeTests {
    @Test func anOldStoreLearnsFromItsFilesAndSendsOnlyWhatIsNew() async throws {
        let scratch = try Scratch(reader: TrainingReader(learned: false)), old = scratch.store
        try old.importFile(NightTests.sleepFile(), defaultUTCOffset: 0)
        try old.importFile(monitoring([Minute(at: 7200, heart: 50, steps: 20)] + morning(5)), defaultUTCOffset: 0)
        try old.importFile(monitoring(morning(5, from: 60000), created: unixMidnight + 60000), defaultUTCOffset: 0)
        try old.importFile(file(["workout \(at(0, 14)) 120 150", "recovery \(at(0, 15)) 90", "acute \(at(0, 15)) 300",
                                 "vo2 \(at(0, 15)) 47 1"], created: at(0, 14)), defaultUTCOffset: 0)
        // Take away what the first store did not have.
        try await old.database.write { db in
            try db.execute(sql: """
                DROP TABLE recovery; DROP TABLE training_load; DROP TABLE vo2_max; DROP TABLE workout_minute;
                DELETE FROM grdb_migrations WHERE identifier = '2';
                UPDATE file SET store = 1;
                """)
        }
        // One destination is up to date, the other half way.
        let all = try old.pending(.health, limit: 1000)
        try old.confirm(.health, through: all.last!.number)
        try old.confirm(.homeAssistant, through: all[all.count / 2].number)
        let waiting = try old.pending(.homeAssistant, limit: 1000)

        let store = try scratch.open()
        try await store.readAgain()
        let new = Change.Item.samples(.heartRate, hour: unixMidnight / 3600 + 14)
        #expect(try store.pending(.health, limit: 1000).map(\.item) == [new])
        let pending = try store.pending(.homeAssistant, limit: 1000)
        #expect(Array(pending.dropLast()) == waiting && pending.last?.item == new)
        #expect(try store.samples(.heartRate, from: at(0, 14), to: at(0, 15)).map(\.value) == [152, 152])
        #expect(try store.recovery()?.minutes == 90)
        #expect(try store.trainingLoad(weeks: 1, before: at(1, 0)).map(\.load) == [300])
        #expect(try store.vo2Max(from: 0, to: .max).map(\.value) == [47])
    }
}
