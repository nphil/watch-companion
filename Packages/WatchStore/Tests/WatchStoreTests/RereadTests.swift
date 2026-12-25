import Foundation
import PretendData
import Synchronization
import Testing
import WatchData
@testable import WatchStore

/// Reads like the made-up brand, and later understands more: every heart rate is `more` higher. `onRead` is told the
/// number of each piece it reads.
private final class LearningReader: WatchReader {
    let version: Int
    private let more: Int
    private let onRead: @Sendable (Int) -> Void
    private let count = Mutex(0)

    init(version: Int = 2, more: Int = 0, onRead: @escaping @Sendable (Int) -> Void = { _ in }) {
        (self.version, self.more, self.onRead) = (version, more, onRead)
    }

    var reads: Int { count.withLock { $0 } }

    func covers(_ longer: [UInt8], _ shorter: [UInt8]) -> Bool { PretendReader().covers(longer, shorter) }

    func read(_ bytes: [UInt8], defaultUTCOffset: Int) -> WatchReport? {
        onRead(count.withLock { $0 += 1; return $0 })
        var report = PretendReader().read(bytes, defaultUTCOffset: defaultUTCOffset)
        if more != 0, let heart = report?.monitoring?.heartRate {
            report?.monitoring?.heartRate = heart.map { Sample(time: $0.time, value: $0.value + more) }
        }
        return report
    }
}

struct RereadTests {
    private let all = 0..<(Int.max / 2)

    /// A file a day, with a night, and a hike every other day.
    private func file(_ day: Int) -> [UInt8] {
        let start = unixMidnight + day * 86400
        var lines = ["pretend \(start) 0", "sleep \(start + 3600) \(start + 25200) \(70 + day % 20)",
                     "stage \(start + 3600) \(start + 7200) 3", "minute \(start + 7000) \(50 + day % 7) 0"]
        lines += (0..<120).map { "minute \(start + 36000 + $0 * 60) \(60 + ($0 + day) % 30) \(($0 + 1) * 10)" }
        if day.isMultiple(of: 2) { lines.append("hike \(start + 50000) 3000 110") }
        return Array((lines + [""]).joined(separator: "\n").utf8)
    }

    /// Everything a screen or a destination can read.
    private func contents(_ store: WatchStore) throws -> [String] {
        let days = (0..<40).map { LocalDay(daysSince1970: firstDay.daysSince1970 + $0) }
        var nights = try store.nights(from: days[0], through: days[39])
        for index in nights.indices { nights[index].updated = 0 }
        return try Metric.allCases.map { "\($0) \(try store.samples($0, from: all.lowerBound, to: all.upperBound))" }
            + store.days(from: days[0], through: days[39]).map { "\($0)" } + nights.map { "\($0)" }
            + store.activities(limit: 99).map { "\($0)" } + store.ways().map { "\($0)" }
            + store.storedFiles().map { "\($0.key) \($0.size) \($0.isDamaged)" }
    }

    private func caughtUp(_ store: WatchStore) throws {
        let last = try store.pending(.homeAssistant, limit: 99999).last?.number
        try last.map { try store.confirm(.homeAssistant, through: $0) }
    }

    private func isLeft(_ scratch: Scratch) -> Bool {
        FileManager.default.fileExists(atPath: scratch.folder.appending(path: "again").path)
    }

    @Test func whatComesOutTheSameIsNoNews() async throws {
        let scratch = try Scratch()
        for day in 0..<10 { try scratch.store.importFile(file(day), defaultUTCOffset: 0) }
        try caughtUp(scratch.store)
        let before = try contents(scratch.store)

        let store = try scratch.open(LearningReader())
        #expect(try store.storedFiles().allSatisfy { $0.readerVersion == 1 }, "opening reads nothing")
        #expect(try await store.readAgain() == 10)
        #expect(try store.storedFiles().allSatisfy { $0.readerVersion == 2 })
        #expect(try store.pending(.homeAssistant, limit: 99).isEmpty)
        #expect(try contents(store) == before && !isLeft(scratch))
        #expect(try await store.readAgain() == 0)
    }

    @Test func onlyWhatDiffersIsNewsInTheOrderOfTime() async throws {
        let scratch = try Scratch()
        for day in 0..<4 { try scratch.store.importFile(file(day), defaultUTCOffset: 0) }
        try caughtUp(scratch.store)
        let store = try scratch.open(LearningReader(more: 5))
        try await store.readAgain()

        let news = try store.pending(.homeAssistant, limit: 999).map(\.item)
        let hours = news.compactMap { if case .samples(let metric, let hour) = $0 { metric == .heartRate ? hour : -1 } else { nil } }
        #expect(hours.count == 12 && hours == hours.sorted() && hours[0] == unixMidnight / 3600 + 1)
        #expect(news.count == 16, "and the four nights, whose average is another")
        // As if the new reader had read them from the start.
        let fresh = try Scratch(reader: LearningReader(more: 5))
        for day in 0..<4 { try fresh.store.importFile(file(day), defaultUTCOffset: 0) }
        #expect(try contents(store) == contents(fresh.store))
    }

    /// Cut off after some files, while a new file comes in; the next start goes on where it was.
    @Test func cutOffItGoesOnAndMissesNothing() async throws {
        let scratch = try Scratch()
        for day in 0..<30 { try scratch.store.importFile(file(day), defaultUTCOffset: 0) }
        try caughtUp(scratch.store)
        let before = try contents(scratch.store)

        let work = Mutex<Task<Int, any Error>?>(nil)
        // Slow enough that a few portions are needed.
        let slow = LearningReader(more: 5) { number in
            usleep(40_000)
            if number == 12 { work.withLock { $0?.cancel() } }
        }
        let first = try scratch.open(slow)
        let running = Task { try await first.readAgain() }
        work.withLock { $0 = running }
        await #expect(throws: CancellationError.self) { try await running.value }
        #expect(slow.reads >= 12 && slow.reads < 30 && isLeft(scratch))
        #expect(try contents(first) == before, "the old values stay, all of them")

        let second = LearningReader(more: 5), store = try scratch.open(second)
        #expect(try store.importFile(file(35), defaultUTCOffset: 0) == .added)
        #expect(try store.activities(limit: 1).count == 1 && store.day(LocalDay(daysSince1970: firstDay.daysSince1970 + 35))?.steps == 1200)
        try await store.readAgain()
        #expect(second.reads < 30, "what was read is not read again")
        let fresh = try Scratch(reader: LearningReader(more: 5))
        for day in Array(0..<30) + [35] { try fresh.store.importFile(file(day), defaultUTCOffset: 0) }
        #expect(try contents(store) == contents(fresh.store))
        #expect(!isLeft(scratch))
    }

    /// While files are read again, one grows, one is new, and the person changes things.
    @Test func whatHappensMeanwhileIsKept() async throws {
        let scratch = try Scratch()
        let short = Array(file(3).prefix(1200)), cut = Array(short[...(short.lastIndex(of: 10)!)])
        for bytes in [file(0), file(1), file(2), cut] { try scratch.store.importFile(bytes, defaultUTCOffset: 0) }
        try caughtUp(scratch.store)
        let hikes = [0, 2].map { "act-\(unixMidnight + $0 * 86400 + 50000)" }
        let writer = Mutex<WatchStore?>(nil)
        let grown = file(3), new = file(6)
        let store = try scratch.open(LearningReader { number in
            guard number == 4, let store = writer.withLock({ $0 }) else { return }
            _ = try? store.importFile(grown, defaultUTCOffset: 0)
            _ = try? store.importFile(new, defaultUTCOffset: 0)
            try? store.rename(activity: hikes[0], to: "Ridge")
            try? store.remove(activity: hikes[1])
        })
        writer.withLock { $0 = store }
        try await store.readAgain()
        writer.withLock { $0 = nil }

        #expect(try store.storedFiles().map(\.size) == [file(0), file(1), file(2), grown, new].map(\.count))
        #expect(try store.activities(limit: 9).map(\.name) == [nil, "Ridge"])
        #expect(try store.ways().count == 2)
        let days = try store.pending(.homeAssistant, limit: 999).compactMap { if case .day(let day) = $0.item { day.daysSince1970 - firstDay.daysSince1970 } else { nil } }
        #expect(days == [3, 6], "nothing about the others")
        #expect(try store.day(LocalDay(daysSince1970: firstDay.daysSince1970 + 3))?.steps == 1200)
        try store.rename(activity: hikes[0], to: nil)
        #expect(try store.activity(id: hikes[0])?.name == nil)
    }

    @Test func aLostFileKeepsTheOldValues() async throws {
        let scratch = try Scratch()
        for day in 0..<3 { try scratch.store.importFile(file(day), defaultUTCOffset: 0) }
        let before = try contents(scratch.store)
        try FileManager.default.removeItem(at: scratch.store.fileURLs()[1])
        let store = try scratch.open(LearningReader(more: 5))
        await #expect(throws: CocoaError.self) { try await store.readAgain() }
        #expect(try contents(store) == before)
    }

    /// A new table must be named in `Reread`, or it would keep what an old reader said.
    @Test func everyTableIsThoughtOf() throws {
        let scratch = try Scratch()
        let tables = try scratch.store.database.read {
            try String.fetchAll($0, sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name <> 'grdb_migrations'")
        }
        #expect(Set(tables) == Set(WatchStore.plainTables + WatchStore.numberedTables + WatchStore.ownTables))
    }

    // MARK: Many at once

    @Test func manyFilesAtOnceAreLikeOneByOne() throws {
        let long = file(3), short = Array(long[...long[..<900].lastIndex(of: 10)!])
        let start = unixMidnight + 3 * 86400, other = Array("pretend \(start) 0\nminute \(start + 80000) 99 5000\n".utf8)
        let files = [file(0), file(1), file(0), Array("not a watch's file".utf8), short, long, short, Array(file(5).dropLast(9)), other, file(2)]
        let (one, many) = (try Scratch(), try Scratch())
        for scratch in [one, many] { try scratch.store.importFile(file(1), defaultUTCOffset: 0) }
        let results = try files.map { try one.store.importFile($0, defaultUTCOffset: 0) }
        #expect(try many.store.importFiles(files, defaultUTCOffset: 0) == results)
        #expect(results == [.added, .unchanged, .unchanged, .added, .added, .updated, .unchanged, .added, .added, .added])
        #expect(try contents(many.store) == contents(one.store))
        #expect(try many.store.pending(.health, limit: 9999) == one.store.pending(.health, limit: 9999))
        func names(_ scratch: Scratch) throws -> [String] {
            try FileManager.default.contentsOfDirectory(atPath: scratch.folder.appending(path: "files").path).sorted()
        }
        #expect(try names(many) == names(one))
        #expect(try names(many) == many.store.fileURLs().map(\.lastPathComponent).sorted())
    }

    @Test func manyFilesCutOffLeaveNothing() throws {
        struct Cut: Error {}
        let scratch = try Scratch(), files = (0..<5).map(file)
        #expect(throws: Cut.self) {
            _ = try scratch.store.importFiles(files, source: nil, defaultUTCOffset: 0) { throw Cut() }
        }
        #expect(try scratch.store.holdings() == Holdings() && scratch.store.storedFiles().isEmpty)
        #expect(try scratch.store.importFiles(files, defaultUTCOffset: 0) == Array(repeating: .added, count: 5))
        #expect(try scratch.store.importFiles([], defaultUTCOffset: 0).isEmpty)
    }
}

struct WayTests {
    /// A walk of `seconds`, 1.4 m/s, winding, with whatever `change` does to it.
    private func walk(_ seconds: Int, _ change: (Int, inout Double, inout Double) -> Void = { _, _, _ in }) -> Track {
        var track = Track()
        for second in 0..<seconds {
            var latitude = 38.57 + Double(second) * 1.2e-5, longitude = -78.29 + sin(Double(second) / 400) * 0.002
            change(second, &latitude, &longitude)
            track.append(TrackPoint(time: Date(timeIntervalSince1970: Double(unixMidnight + second)), latitude: latitude, longitude: longitude))
        }
        return track
    }

    private func metres(_ a: ActivityWay.Position, _ b: ActivityWay.Position) -> (Double, Double) {
        ((b.longitude - a.longitude) * 111_195 * cos(38.57 * .pi / 180), (b.latitude - a.latitude) * 111_195)
    }

    @Test func fewPointsStayCloseToALongRecording() {
        let track = walk(40_000)
        let started = ContinuousClock.now
        let line = Way.line(of: track, sport: "hiking")
        #expect(ContinuousClock.now - started < .seconds(5))
        #expect(line.count > 50 && line.count <= 300)
        #expect(line.first == ActivityWay.Position(latitude: track.latitude(at: 0)!, longitude: track.longitude(at: 0)!))
        for second in stride(from: 0, to: track.count, by: 97) {
            let place = ActivityWay.Position(latitude: track.latitude(at: second)!, longitude: track.longitude(at: second)!)
            let nearest = zip(line, line.dropFirst()).map { a, b in
                let (dx, dy) = metres(a, b), (x, y) = metres(a, place)
                let along = min(max((x * dx + y * dy) / (dx * dx + dy * dy), 0), 1)
                return hypot(x - along * dx, y - along * dy)
            }.min()!
            #expect(nearest < 8.1)
        }
    }

    @Test func aStraightWayIsTwoPointsAndNoWayIsNone() {
        var track = Track()
        for second in 0..<500 {
            track.append(TrackPoint(time: Date(timeIntervalSince1970: Double(second)), latitude: 38.57 + Double(second) * 1e-5, longitude: -78.29))
        }
        #expect(Way.line(of: track, sport: "hiking").count == 2)
        #expect(Way.line(of: Track(), sport: "hiking").isEmpty)
    }

    @Test func aWrongPlaceDrawsNoSpike() {
        let clean = walk(4000)
        // The first fix is far off, one place in the middle jumps, and a few in a row near the end.
        let track = walk(4000) { second, latitude, longitude in
            if second < 5 { latitude += 0.3 }
            if second == 2000 { longitude += 0.05 }
            if (3500..<3520).contains(second) { latitude -= 0.02 }
        }
        for sport in ["hiking", "cycling"] {
            let line = Way.line(of: track, sport: sport)
            #expect(line.allSatisfy { $0.latitude < 38.63 && abs($0.longitude + 78.29) < 0.0021 })
            #expect(abs(line.count - Way.line(of: clean, sport: sport).count) < 12)
        }
        // On foot nobody gets there in ten minutes; it is most of the recording though, so it is where they went.
        let ferry = walk(4000) { second, latitude, _ in if second >= 2000 { latitude += 0.5 } }
        #expect(Way.line(of: ferry, sport: "walking").last!.latitude > 39)
    }
}
