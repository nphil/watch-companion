import AppCore
import Foundation
import GarminFiles
import GarminHistory
import PretendZip
import Synchronization
import Testing
import WatchData
import WatchStore

struct GarminHistoryTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "history-\(UUID().uuidString)")
    let store: WatchStore

    init() throws {
        store = try WatchStore(folder: folder.appending(path: "store"), reader: GarminReader())
    }

    func take(_ url: URL, progress: @Sendable (HistoryImport.Progress) -> Void = { _ in }) async throws
        -> HistoryImport.Progress {
        try await HistoryImport.run(url, reader: GarminHistory(), store: store, defaultUTCOffset: 0,
                                    scratch: folder.appending(path: "scratch"), progress: progress)
    }

    func export(_ parts: [[PretendZip.File]], names: [UInt8]? = nil, isZip64: Bool = false) throws -> URL {
        try PretendExport.write(PretendExport.export(parts, names: names, isZip64: isZip64), into: folder)
    }

    static let morning = PretendExport.morning

    static func parts() -> [[PretendZip.File]] {
        [
            [.init("a@b_1.fit", PretendExport.run(morning)), .init("a@b_2.fit", PretendExport.settings()),
             .init("a@b_3.fit", PretendExport.course()), .init("a@b_4.fit", PretendExport.run(morning + 86_400))],
            [.init("deep.zip", PretendZip.archive([
                .init("x.fit", PretendExport.run(morning + 2 * 86_400)),
                .init("y", PretendExport.day(morning + 2 * 86_400, steps: 900)),
            ]), isDeflated: false)],
        ]
    }

    @Test(arguments: [false, true])
    func takesEverythingInAnExportWithArchivesInside(isZip64: Bool) async throws {
        let names = PretendExport.names([
            (Self.morning + 1, "Sunset loop", "running"), (Self.morning + 86_400, "Running", "running"),
        ])
        let url = try export(Self.parts(), names: names, isZip64: isZip64)
        let report = try await take(url)
        #expect(report.activities == 3)
        #expect(report.added == 4)
        #expect(report.skipped == 2)
        #expect(report.damaged == 0)
        #expect(report.days == 1)
        #expect(report.share == 1)
        #expect(try store.activity(id: "act-\(Self.morning)")?.name == "Sunset loop")
        #expect(try store.activity(id: "act-\(Self.morning + 86_400)")?.name != "Running")
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "scratch").path))

        // The same export again changes nothing.
        let holdings = try store.holdings()
        let again = try await take(url)
        #expect(again.isNothingNew)
        #expect(try store.holdings() == holdings)
        #expect(try store.storedFiles().count == 4)
    }

    @Test func aNameTypedHereStays() async throws {
        let url = try export(Self.parts(), names: PretendExport.names([(Self.morning, "Theirs", "running")]))
        _ = try await take(url)
        try store.rename(activity: "act-\(Self.morning)", to: "Mine")
        _ = try await take(url)
        #expect(try store.activity(id: "act-\(Self.morning)")?.name == "Mine")
    }

    @Test func namesNeedNoRecordingAndTheBarIsNotFullWhileTheyAreGiven() async throws {
        _ = try await take(export(Self.parts()))
        for file in try store.fileURLs() { try FileManager.default.removeItem(at: file) }
        let names = PretendExport.names((0..<60).map { (Self.morning + $0 * 86_400, "Theirs \($0)", "running") })
        let seen = Mutex<[Double]>([])
        _ = try await take(export([], names: names)) { progress in seen.withLock { $0.append(progress.share) } }
        #expect(try store.activity(id: "act-\(Self.morning)")?.name == "Theirs 0")
        let shares = seen.withLock { $0 }
        #expect(shares.count > 2 && shares == shares.sorted())
        #expect(shares.last == 1 && shares.dropLast().allSatisfy { $0 < 1 })
    }

    @Test func anInnerArchiveThatWouldFillThePhoneIsNotUnpacked() async throws {
        let url = try export(Self.parts())
        let error = await #expect(throws: CocoaError.self) {
            try await HistoryImport.run(url, reader: GarminHistory(reserve: .max), store: store, defaultUTCOffset: 0,
                                        scratch: folder.appending(path: "scratch"))
        }
        #expect(error?.code == .fileWriteOutOfSpace)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "scratch").path))
    }

    @Test func aDamagedPartLosesOnlyItself() async throws {
        var broken = PretendExport.run(Self.morning + 500_000)
        broken.removeSubrange(0..<10)
        var parts = Self.parts()
        parts.append([.init("broken.fit", broken)])
        parts.append([.init("cut.zip", Array(PretendZip.archive([.init("z.fit", PretendExport.run(0))]).prefix(60)))])
        let report = try await take(export(parts))
        #expect(report.activities == 3)
        #expect(report.damaged == 2)
    }

    @Test func aCutExportIsRefusedAndAPlainRecordingIsTaken() async throws {
        let whole = PretendExport.export(Self.parts())
        let cut = try PretendExport.write(Array(whole.prefix(whole.count / 2)), into: folder, "cut.zip")
        await #expect(throws: (any Error).self) { try await take(cut) }
        let one = try PretendExport.write(PretendExport.run(Self.morning), into: folder, "one.fit")
        #expect(try await take(one).activities == 1)
    }

    @Test func cancelledAndGoneOnItIsTheSameAsInOneGo() async throws {
        let many = (0..<200).map { PretendZip.File("\($0).fit", PretendExport.run(Self.morning + $0 * 7200)) }
        let url = try export([many])
        let store = store
        let task = Task {
            try await HistoryImport.run(url, reader: GarminHistory(), store: store, defaultUTCOffset: 0,
                                        scratch: folder.appending(path: "scratch")) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        let kept = try store.holdings().activities
        #expect(kept > 0 && kept < 200)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "scratch").path))
        #expect(try await take(url).activities == 200 - kept)
        #expect(try store.holdings().activities == 200)
    }

    @Test func twoWatchesAtOnceKeepEveryRecordingAndCountNoStepTwice() async throws {
        let morning = Self.morning
        let url = try export([[
            .init("a.fit", PretendExport.day(morning, steps: 900, serial: 1)),
            .init("b.fit", PretendExport.day(morning, steps: 600, serial: 2)),
            .init("c.fit", PretendExport.run(morning, serial: 1)),
            .init("d.fit", PretendExport.run(morning + 1, serial: 2)),
        ]])
        let report = try await take(url)
        #expect(report.activities == 2 && report.added == 4)
        let day = try #require(try store.days(from: LocalDay(daysSince1970: morning / 86_400),
                                              through: LocalDay(daysSince1970: morning / 86_400)).first)
        #expect(day.steps == 900)
    }

    @Test func exportedRecordingsAreAHistoryAgain() async throws {
        _ = try await take(export(Self.parts()))
        let out = folder.appending(path: "raw.zip")
        try await HistoryImport.export(store, suffix: "fit", to: out)
        let other = try WatchStore(folder: folder.appending(path: "other"), reader: GarminReader())
        let report = try await HistoryImport.run(out, reader: GarminHistory(), store: other, defaultUTCOffset: 0,
                                                 scratch: folder.appending(path: "scratch"))
        #expect(report.activities == 3)
        #expect(try other.storedFiles().count == 4)
    }
}
