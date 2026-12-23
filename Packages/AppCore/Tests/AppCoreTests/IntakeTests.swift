import Foundation
import PretendData
import Testing
import WatchLink
import WatchStore
@testable import AppCore

struct IntakeTests {
    private let bytes = Array("pretend 1766275200 0\nminute 1766275260 60 5\n".utf8)

    private var piece: WatchPiece { WatchPiece(name: "a", size: bytes.count) }

    private func scratch() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "intake-\(UUID().uuidString)")
    }

    @Test func whatCannotBeStoredIsNotConfirmed() throws {
        let folder = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try Stores(in: folder).store(serial: "1", reader: PretendReader())
        // A file where the folder of the raw files belongs: nothing can be written.
        let files = folder.appending(path: "watch-1/files")
        try FileManager.default.removeItem(at: files)
        try Data().write(to: files)
        #expect(!store.keep(piece, bytes))
        #expect(store.wish(for: piece) == .fetch)
    }

    @Test func whatWasConfirmedIsStillThereAfterTheAppWasKilled() throws {
        let folder = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try Stores(in: folder).store(serial: "1", reader: PretendReader()).keep(piece, bytes))
        let store = try Stores(in: folder).store(serial: "1", reader: PretendReader())
        #expect(store.wish(for: piece) == .have)
        #expect(store.wish(for: WatchPiece(name: "a", size: bytes.count + 1)) == .fetch, "it grew")
        #expect(try store.samples(.heartRate, from: 0, to: .max / 2).count == 1)
    }
}
