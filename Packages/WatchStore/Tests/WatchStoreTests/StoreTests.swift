import Foundation
import PretendData
import Testing
import WatchData
@testable import WatchStore

/// A store in a folder that goes away with it.
final class Scratch: Sendable {
    let folder = FileManager.default.temporaryDirectory.appending(path: "store-\(UUID().uuidString)")
    let store: WatchStore

    init(now: Int = 1_900_000_000, reader: any WatchReader = PretendReader()) throws {
        store = try WatchStore(folder: folder, reader: reader, now: { now })
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func open(_ reader: any WatchReader = PretendReader()) throws -> WatchStore {
        try WatchStore(folder: folder, reader: reader)
    }
}

/// Midnight UTC of 2025-12-21.
let unixMidnight = 1_766_275_200
let firstDay = LocalDay(daysSince1970: unixMidnight / 86400)

/// One moment of the watch: heart rate and the walking totals reached, at seconds after `unixMidnight`.
struct Minute {
    var at: Int
    var heart = 60
    var steps: Int
}

/// A monitoring file, started at `created`, from a watch whose local time is UTC plus `offset`.
func monitoring(_ minutes: [Minute], offset: Int = 0, created: Int = unixMidnight) -> [UInt8] {
    let lines = minutes.map { "minute \(unixMidnight + $0.at) \($0.heart) \($0.steps)\n" }
    return Array(("pretend \(created) \(offset)\n" + lines.joined()).utf8)
}

func morning(_ count: Int, from: Int = 36000) -> [Minute] {
    (0..<count).map { Minute(at: from + $0 * 60, heart: 60 + $0 % 7, steps: ($0 + 1) * 10) }
}

struct ImportTests {
    @Test func sameFileTwiceChangesNothing() throws {
        let scratch = try Scratch(), bytes = monitoring(morning(5))
        #expect(try scratch.store.importFile(bytes, source: "a", defaultUTCOffset: 0) == .added)
        let changes = try scratch.store.pending(.homeAssistant, limit: 1000)
        try scratch.store.confirm(.homeAssistant, through: changes.last!.number)

        #expect(try scratch.store.importFile(bytes, source: "a", defaultUTCOffset: 0) == .unchanged)
        #expect(try scratch.store.pending(.homeAssistant, limit: 1000).isEmpty)
        #expect(try scratch.store.hasFile(source: "a", size: bytes.count))
        #expect(try !scratch.store.hasFile(source: "a", size: bytes.count + 1))
    }

    @Test func longerCopyTakesTheShortersPlace() throws {
        let scratch = try Scratch(), short = monitoring(morning(5)), long = monitoring(morning(8))
        try scratch.store.importFile(short, defaultUTCOffset: 0)
        #expect(try scratch.store.importFile(long, defaultUTCOffset: 0) == .updated)
        #expect(try scratch.store.importFile(short, defaultUTCOffset: 0) == .unchanged)

        #expect(try scratch.store.storedFiles().map(\.size) == [long.count])
        #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.folder.appending(path: "files").path)
            .count == 1)
        #expect(try scratch.store.samples(.heartRate, from: 0, to: .max / 2).count == 8)
        #expect(try scratch.store.day(firstDay)?.steps == 80)
    }

    @Test func aDifferentFileWithTheSameIdentityIsKeptToo() throws {
        let scratch = try Scratch()
        try scratch.store.importFile(monitoring(morning(8)), defaultUTCOffset: 0)
        try scratch.store.importFile(monitoring(morning(3, from: 72000)), defaultUTCOffset: 0)
        #expect(try scratch.store.storedFiles().count == 2)
        #expect(try scratch.store.samples(.heartRate, from: 0, to: .max / 2).count == 11)
    }

    @Test func damagedFilesAreKeptAndMarked() throws {
        let scratch = try Scratch()
        let cut = Array(monitoring(morning(20)).dropLast(60))
        try scratch.store.importFile(cut, defaultUTCOffset: 0)
        try scratch.store.importFile(Array("not a watch's file".utf8), defaultUTCOffset: 0)

        let files = try scratch.store.storedFiles()
        #expect(files.map(\.isDamaged) == [true, true])
        #expect(try scratch.store.bytes(ofFile: files[1].key) == Array("not a watch's file".utf8))
        let read = try scratch.store.samples(.heartRate, from: 0, to: .max / 2).count
        #expect(read > 0 && read < 20)
    }

    @Test func aCutOffImportLeavesNothingAndCanBeRepeated() throws {
        struct Cut: Error {}
        let scratch = try Scratch(), bytes = monitoring(morning(5))
        #expect(throws: Cut.self) {
            _ = try scratch.store.importFile(bytes, source: "a", defaultUTCOffset: 0) { throw Cut() }
        }
        let reopened = try scratch.open()
        #expect(try reopened.storedFiles().isEmpty)
        #expect(try reopened.pending(.homeAssistant, limit: 10).isEmpty)
        #expect(try !reopened.hasFile(source: "a", size: bytes.count))

        #expect(try reopened.importFile(bytes, source: "a", defaultUTCOffset: 0) == .added)
        #expect(try reopened.day(firstDay)?.steps == 50)
    }
}

struct DayTests {
    /// Two files of one day: the second starts with the totals reached so far.
    @Test func filesOfOneDayCountNothingTwice() throws {
        let scratch = try Scratch()
        try scratch.store.importFile(monitoring([Minute(at: 36000, steps: 100), Minute(at: 36060, steps: 150)]),
                                     defaultUTCOffset: 0)
        try scratch.store.importFile(monitoring([Minute(at: 36060, steps: 150), Minute(at: 40000, steps: 400)],
                                                created: unixMidnight + 40000), defaultUTCOffset: 0)
        #expect(try scratch.store.day(firstDay)?.steps == 400)
        #expect(try scratch.store.samples(.steps, from: 0, to: .max / 2).map(\.value) == [100, 150, 400])
    }

    /// Flying east at the end of the day: the next file says UTC+9, and the days stay the watch's.
    @Test func daysFollowTheWatchAcrossTimeZones() throws {
        let scratch = try Scratch()
        try scratch.store.importFile(monitoring([
            Minute(at: 3600, steps: 100), Minute(at: 50000, steps: 5000),
            // Exactly midnight: the closing total of the day before.
            Minute(at: 86400, steps: 6000),
        ]), defaultUTCOffset: 0)
        // 16:00 UTC is 01:00 of the day after the next one at UTC+9.
        try scratch.store.importFile(monitoring([Minute(at: 86400 + 57600, steps: 40)], offset: 32400,
                                                created: unixMidnight + 86400 + 57000), defaultUTCOffset: 0)

        #expect(try scratch.store.day(firstDay)?.steps == 6000)
        let later = LocalDay(daysSince1970: firstDay.daysSince1970 + 2)
        #expect(try scratch.store.day(later)?.steps == 40)
        #expect(try scratch.store.day(later)?.utcOffset == 32400)
        let steps = try scratch.store.samples(.steps, from: 0, to: .max / 2)
        #expect(steps.map(\.time) == [unixMidnight + 3600, unixMidnight + 50000, unixMidnight + 86399,
                                      unixMidnight + 144000])
        let zones = try scratch.store.samples(.utcOffset, from: 0, to: .max / 2)
        #expect(zones.map(\.value) == [0, 0, 0, 540])
    }
}

struct DeliveryTests {
    @Test func whatChangesAfterSendingIsPendingAgain() throws {
        let scratch = try Scratch(), store = scratch.store
        try store.importFile(monitoring(morning(5)), defaultUTCOffset: 0)
        let sent = try store.pending(.homeAssistant, limit: 1000)
        #expect(sent.contains { $0.item == .samples(.heartRate, hour: unixMidnight / 3600 + 10) })

        // The hour grows while its first version is on the way.
        try store.importFile(monitoring(morning(6)), defaultUTCOffset: 0)
        try store.confirm(.homeAssistant, through: sent.last!.number)
        let again = try store.pending(.homeAssistant, limit: 1000).map(\.item)
        #expect(again.contains(.samples(.heartRate, hour: unixMidnight / 3600 + 10)))
        #expect(again.contains(.day(firstDay)))
        // Another destination still has everything to get.
        #expect(try store.pending(.health, limit: 1000).count >= again.count)
    }

    @Test func recomputingAnUnchangedStoreSendsNothingNewOfTheSamples() throws {
        let scratch = try Scratch(), store = scratch.store
        try store.importFile(monitoring(morning(90)), defaultUTCOffset: 0)
        try store.importFile(monitoring(morning(5, from: 60000), created: unixMidnight + 60000), defaultUTCOffset: 0)
        let before = try store.pending(.homeAssistant, limit: 1000)
        try store.confirm(.homeAssistant, through: before.last!.number)
        let samples = try store.samples(.steps, from: 0, to: .max / 2)

        try store.recompute()
        #expect(try store.samples(.steps, from: 0, to: .max / 2) == samples)
        #expect(try !store.pending(.homeAssistant, limit: 1000).contains {
            if case .samples = $0.item { true } else { false }
        })
    }
}

struct ReaderTests {
    @Test func aNewerReaderReadsTheKeptFilesAgain() throws {
        let scratch = try Scratch()
        try scratch.store.importFile(monitoring(morning(5)), defaultUTCOffset: 0)
        #expect(try scratch.store.storedFiles().map(\.readerVersion) == [1])
        let newer = try scratch.open(PretendReader(version: 2))
        #expect(try newer.storedFiles().map(\.readerVersion) == [2])
        #expect(try newer.day(firstDay)?.steps == 50)
    }
}

struct NightTests {
    static func sleepFile() -> [UInt8] {
        var text = "pretend \(unixMidnight + 8 * 3600) 0\nsleep \(unixMidnight + 3600) \(unixMidnight + 25200) 81\n"
        var start = 3600
        for (end, level) in [(7200, 2), (14400, 3), (21600, 4), (25200, 1)] {
            text += "stage \(unixMidnight + start) \(unixMidnight + end) \(level)\n"
            start = end
        }
        return Array(text.utf8)
    }

    @Test func aNightLearnsFromSamplesThatComeLater() throws {
        let scratch = try Scratch(), store = scratch.store
        try store.importFile(Self.sleepFile(), defaultUTCOffset: 0)
        var night = try #require(try store.nights(on: firstDay).first)
        #expect(night.score == 81 && night.averageHeartRate == nil)
        #expect(night.asleepMinutes == 300 && night.minutes(of: .awake) == 60)
        let sent = try store.pending(.homeAssistant, limit: 100)
        try store.confirm(.homeAssistant, through: sent.last!.number)

        try store.importFile(monitoring([Minute(at: 7200, heart: 50, steps: 0), Minute(at: 7260, heart: 54, steps: 0)]),
                             defaultUTCOffset: 0)
        night = try #require(try store.night(id: night.id))
        #expect(night.averageHeartRate == 52 && night.minimumHeartRate == 50)
        #expect(try store.pending(.homeAssistant, limit: 100).contains { $0.item == .night(night.id) })
    }
}

struct ReadTests {
    @Test func bucketsMatchTheSamples() throws {
        let scratch = try Scratch(), store = scratch.store
        try store.importFile(monitoring(morning(200)), defaultUTCOffset: 0)
        let from = unixMidnight + 36000 + 90, to = from + 9000
        let samples = try store.samples(.heartRate, from: from, to: to)
        // Slices of 50 minutes, which some hours lie in completely and others straddle; and of two hours and more.
        for count in [3, 1] {
            let width = (to - from + count - 1) / count
            let expected = Dictionary(grouping: samples) { ($0.time - from) / width }.sorted { $0.key < $1.key }
            let buckets = try store.buckets(.heartRate, from: from, to: to, count: count)
            #expect(buckets.map(\.count) == expected.map(\.value.count))
            #expect(buckets.map(\.lowest) == expected.map { $0.value.map(\.value).min()! })
            #expect(buckets.map(\.highest) == expected.map { $0.value.map(\.value).max()! })
        }
        #expect(try store.latest(.heartRate)?.time == unixMidnight + 36000 + 199 * 60)
    }

    @Test func theUsualRangeNeedsTwoWeeks() throws {
        let scratch = try Scratch(), store = scratch.store
        for day in 0..<20 {
            try store.importFile(monitoring([Minute(at: day * 86400 + 3600, steps: (day + 1) * 100)],
                                            created: unixMidnight + day * 86400), defaultUTCOffset: 0)
        }
        func day(_ n: Int) -> LocalDay { LocalDay(daysSince1970: firstDay.daysSince1970 + n) }
        #expect(try store.usualRange(.steps, before: day(13)) == nil)
        let usual = try #require(try store.usualRange(.steps, before: day(20)))
        #expect(abs(usual.lowerBound - 290) < 0.001 && abs(usual.upperBound - 1810) < 0.001)
    }

    @Test func screensHearOfChanges() async throws {
        let scratch = try Scratch()
        var updates = scratch.store.updates().makeAsyncIterator()
        try scratch.store.importFile(monitoring(morning(2)), defaultUTCOffset: 0)
        #expect(await updates.next() != nil)
    }
}
