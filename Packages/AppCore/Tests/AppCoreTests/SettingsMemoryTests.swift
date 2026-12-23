import Foundation
import PretendData
import Testing
import WatchLink
import WatchStore
@testable import AppCore

struct SettingsMemoryTests {
    private let home = SettingsPage(number: 36352, title: "Settings", rows: [
        SettingsRow(id: 3, title: "System", control: .link(SettingsAddress(page: 26))),
        SettingsRow(id: 1, title: "Gadgets", control: .header),
        SettingsRow(id: 2, title: "Power", control: .link(SettingsAddress(page: 19))),
    ])

    @Test func aPageTheLinkWasLostOverStaysAwayUntilNewSoftware() {
        var memory = SettingsMemory()
        memory.keep(home, isFirst: true, software: "12.25")
        memory.lost(page: 19, software: "12.25")
        #expect(memory.avoids(19, software: "12.25"))
        #expect(memory.firstPage(software: "12.25")?.rows.map(\.title) == ["System"], "and its header with it")
        #expect(!memory.avoids(19, software: "12.30"))
        #expect(memory.firstPage(software: "12.30") == home)
    }

    /// Else the watch would be asked again after every reconnect, and restart every time.
    @Test func aFirstPageThatNeverCameIsAskedForOnce() {
        var memory = SettingsMemory()
        #expect(memory.asksFirstPage(software: "12.25"))
        memory.lost(page: 36352, software: "12.25")
        #expect(!memory.asksFirstPage(software: "12.25"))
        #expect(memory.asksFirstPage(software: "12.30"))
    }

    @Test func aPageReadBeforeIsNotToBlame() {
        var memory = SettingsMemory()
        memory.keep(home, isFirst: true, software: "12.25")
        memory.lost(page: 36352, software: "12.25")
        #expect(memory.asksFirstPage(software: "12.25"), "someone walked away")
        #expect(memory.firstPage(software: "12.25") == home)
        memory.lost(page: 36352, software: "12.30")
        #expect(!memory.asksFirstPage(software: "12.30"), "never read with this software")
        #expect(memory.firstPage(software: "12.30") == nil)
    }

    @Test func itIsKeptWithTheWatchsData() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var memory = SettingsMemory()
        memory.keep(home, isFirst: true, software: "12.25")
        memory.lost(page: 19, software: "12.25")
        try WatchStore(folder: folder, reader: PretendReader()).remember(memory)
        #expect(try WatchStore(folder: folder, reader: PretendReader()).settingsMemory == memory)
    }

    @Test func theAnswersKeepTheNewestOfEachPage() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let answers = SettingsAnswers(folder: folder)
        try answers.keep(page: 26, isValues: false, bytes: [1])
        try answers.keep(page: 26, isValues: true, bytes: [2])
        try answers.keep(page: 26, isValues: false, bytes: [3])
        let kept = try JSONDecoder().decode([String: [String: Data]].self, from: Data(contentsOf: answers.file))
        #expect(kept == ["26": ["page": Data([3]), "values": Data([2])]])
    }
}
