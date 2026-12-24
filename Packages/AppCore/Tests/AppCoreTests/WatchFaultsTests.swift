import AppCore
import Foundation
import Testing
import WatchLink

struct WatchFaultsTests {
    private let folder = URL.temporaryDirectory.appending(path: "faults-\(UUID().uuidString)", directoryHint: .isDirectory)
    private let crash = Array("Error: Watchdog Tripped\r\nTime: 2026-12-24T06:29:00Z\r\nApp-Name: Face\r\n".utf8)

    private func piece(_ size: Int, _ name: String = "255-244-1-7.log") -> WatchPiece {
        WatchPiece(name: name, size: size, isFault: true)
    }

    @Test func fetchesAReportOnceAndAgainWhenItGrew() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let faults = WatchFaults(folder: folder)
        #expect(faults.files.isEmpty)
        #expect(faults.wish(for: piece(crash.count)) == .fetch)
        #expect(faults.keep(piece(crash.count), crash))
        // Another launch finds it.
        let later = WatchFaults(folder: folder)
        #expect(later.wish(for: piece(crash.count)) == .ignore)
        #expect(later.wish(for: piece(crash.count * 2)) == .fetch)
        #expect(later.keep(piece(crash.count * 2), crash + crash))
        #expect(try later.files.map { try Data(contentsOf: $0) } == [Data(crash + crash)])
    }

    /// Should asking for a report be what makes the watch restart, it must not happen at every sync.
    @Test func leavesAReportAloneThatNeverArrives() {
        defer { try? FileManager.default.removeItem(at: folder) }
        let asked = (0..<5).map { _ in WatchFaults(folder: folder).wish(for: piece(80)) }
        #expect(asked == [.fetch, .fetch, .ignore, .ignore, .ignore])
        #expect(WatchFaults(folder: folder).wish(for: piece(80, "255-245-2-8.log")) == .fetch, "another one is tried")
        #expect(WatchFaults(folder: folder).wish(for: piece(9_000_000, "255-245-3-9.log")) == .ignore)
    }

    @Test func readsWhatCanBeRead() {
        #expect(WatchFaults.words(crash) == ["Error: Watchdog Tripped", "Time: 2026-12-24T06:29:00Z", "App-Name: Face"])
        #expect(WatchFaults.words([0, 1, 2] + Array("reset".utf8) + [0, 65, 66, 0] + Array("task gui".utf8)) == ["reset", "task gui"])
        #expect(WatchFaults.words([0, 1, 0xFE, 0x20]) == ["0001fe20"])
        #expect(WatchFaults.words([]).isEmpty)
        #expect(WatchFaults.words(Array((1...500).map { "line \($0)\n" }.joined().utf8)).count == 120)
    }
}
