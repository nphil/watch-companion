import Foundation
import Testing
import WatchStore
@testable import HomeLink

/// Everything the store holds of a metric, as Home Assistant would have it.
func stored(_ store: WatchStore, _ metric: Metric) throws -> [Int: Double] {
    Dictionary(uniqueKeysWithValues: try store.samples(metric, from: 0, to: .max / 2).map { ($0.time, $0.value) })
}

struct SendingTests {
    let now = unixMidnight + 2 * 86400

    func link(_ scratch: Scratch, now: Int? = nil) throws -> HomeLink {
        let time = now ?? self.now
        return try HomeLink(store: scratch.store, pairing: pairing, now: { time })
    }

    @Test(arguments: [FakeHome.Mood.wrongSignature, .wrongReplyTo, .empty, .serverError, .lost])
    func nothingIsLostWithoutAGoodAnswer(_ mood: FakeHome.Mood) async throws {
        let scratch = try Scratch(), home = FakeHome()
        try scratch.store.importFile(monitoring(day: 1, upTo: 600), defaultUTCOffset: 0)
        let link = try link(scratch)
        #expect(try await link.sync(device: device, over: home).outcome == .delivered)
        try scratch.store.importFile(monitoring(day: 1, upTo: 1200), defaultUTCOffset: 0)
        let confirmed = try scratch.store.confirmed(.homeAssistant)

        // Both addresses get the same bad answer.
        await home.set(mood: [mood, mood])
        #expect(try await link.sync(device: device, over: home).outcome == .noAnswer)
        #expect(try scratch.store.confirmed(.homeAssistant) == confirmed)

        #expect(try await link.sync(device: device, over: home).outcome == .delivered)
        #expect(await home.series()["heart_rate"] == (try stored(scratch.store, .heartRate)))
        #expect(await home.series()["steps_day"]?.count == 20)
    }

    @Test func anUnansweredBatchIsBuiltAgainTheSame() async throws {
        let scratch = try Scratch(), home = FakeHome()
        try scratch.store.importFile(monitoring(day: 1, upTo: 600), defaultUTCOffset: 0)
        let first = try link(scratch)
        _ = try await first.sync(device: device, over: home)
        try scratch.store.importFile(monitoring(day: 1, upTo: 1200), defaultUTCOffset: 0)

        // Home Assistant takes it, the answer is lost, the app is started again a minute later.
        await home.set(mood: [.replyLost, .replyLost])
        _ = try await first.sync(device: device, over: home)
        _ = try await link(scratch, now: now + 60).sync(device: device, over: home)

        let ids = json(await home.taken).compactMap { $0["batch_id"] as? String }
        #expect(ids.count == 3 && ids[1] == ids[2] && ids[0] != ids[1])
    }

    /// Three weeks collected before pairing with a day missing, pieces that must be made smaller, and a line that drops.
    @Test func aBacklogArrivesCompleteInPieces() async throws {
        let scratch = try Scratch(), home = FakeHome()
        for day in -20...0 where day != -17 {
            try scratch.store.importFile(monitoring(day: day, every: 300), defaultUTCOffset: 0)
        }
        await home.set(limit: 20_000)
        var outcome = Outcome.noAnswer
        for attempt in 0..<200 where outcome != .delivered {
            // The app is killed and started again and again; every third message or answer goes missing.
            let moods: [FakeHome.Mood] = attempt % 2 == 0 ? [.fine, .fine, .lost, .lost] : [.replyLost, .replyLost]
            await home.set(mood: moods)
            outcome = try await link(scratch).sync(device: device, over: home).outcome
        }
        #expect(outcome == .delivered)
        for metric in [Metric.heartRate, .steps, .utcOffset] {
            #expect(await home.series()[metric.name] == (try stored(scratch.store, metric)))
        }
        #expect(await home.types().filter { $0 == "batch" }.count > 3)
        // What is older than Home Assistant may keep travels with the range that replaces it.
        let old = json(await home.taken).filter { $0["replace_range"] != nil }
        #expect(!old.isEmpty)
        for body in old {
            let range = try #require(body["replace_range"] as? [String: Int])
            #expect(range["from"]! % 3600 == 0 && range["to"]! % 3600 == 0)
            // It never covers an hour it says nothing about: Home Assistant would lose what it has there.
            let samples = (body["series"] as! [[String: Any]]).flatMap { $0["s"] as! [[NSNumber]] }
            let covered = Set(range["from"]! / 3600..<range["to"]! / 3600)
            #expect(covered.isSubset(of: samples.map { $0[0].intValue / 3600 }))
        }
    }

    @Test func aSwitchedOffKindStaysHereAndArrivesWhenSwitchedOnAgain() async throws {
        let scratch = try Scratch(), home = FakeHome()
        try scratch.store.importFile(monitoring(day: 1, upTo: 600), defaultUTCOffset: 0)
        let link = try link(scratch)
        try await link.choose([.heart, .sleep, .activities, .battery])
        #expect(try await link.sync(device: device, over: home).outcome == .delivered)
        try scratch.store.importFile(monitoring(day: 1, upTo: 1200), defaultUTCOffset: 0)
        #expect(try await link.sync(device: device, over: home).outcome == .delivered)
        #expect(await home.series()["heart_rate"]?.count == 20)
        let early = await home.series()
        #expect(early["steps_day"] == nil && early["tz_offset_min"] == nil)
        #expect(try scratch.store.pending(.homeAssistant, limit: 1).isEmpty)
        let hello = try #require(json(await home.taken).first)
        #expect(hello["capabilities"] as? [String] == ["heart_rate"])

        // The app is started again with the kind switched on.
        let again = try self.link(scratch)
        try await again.choose(Set(DataKind.allCases))
        #expect(try await again.sync(device: device, over: home).outcome == .delivered)
        #expect(await home.series()["steps_day"] == (try stored(scratch.store, .steps)))
        #expect(await home.series()["tz_offset_min"] == (try stored(scratch.store, .utcOffset)))
    }

    @Test func theEncryptedAddressComesFirst() async throws {
        let scratch = try Scratch(), home = FakeHome(), link = try link(scratch)
        _ = try await link.sync(device: device, over: home)
        #expect(await home.hosts == ["outside.test"])

        // Without it the plain one does, after it has shown who it is.
        await home.set(dead: ["outside.test"])
        #expect(try await link.sync(device: device, over: home).outcome == .delivered)
        #expect(await home.hosts.dropFirst() == ["outside.test", "inside.test", "inside.test"])
        #expect(await home.types() == ["hello", "actions", "ping"])
    }

    @Test func aStrangerAtThePlainAddressGetsNothingPersonal() async throws {
        let scratch = try Scratch(), home = FakeHome()
        try scratch.store.importFile(monitoring(day: 1, upTo: 600), defaultUTCOffset: 0)
        await home.set(dead: ["outside.test"])
        await home.set(mood: [.wrongSignature])
        #expect(try await link(scratch).sync(device: device, over: home).outcome == .noAnswer)
        #expect(await home.heard.map { String(decoding: $0, as: UTF8.self) } == [#"{"v":1,"type":"actions"}"#])
    }
}

struct CommandTests {
    let now = unixMidnight

    @Test func askingForValuesTakesNoCommandAndReportsNothing() async throws {
        let scratch = try Scratch(), home = FakeHome(), time = now
        let link = try HomeLink(store: scratch.store, pairing: pairing, now: { time })
        _ = try await link.sync(device: device, over: home)
        await home.ask("one", expiresAt: now + 60)
        #expect(try await link.sync(device: device, over: home).commands.map(\.id) == ["one"])
        try await link.finished("one", .done)
        await home.ask("two", expiresAt: now + 60)

        await home.mark([(id: "a", name: "Garage", text: "Closed"), (id: "b", name: "Outside", text: nil)])
        #expect(try await link.values(over: home) == [HomeValue(id: "a", name: "Garage", text: "Closed"),
                                                     HomeValue(id: "b", name: "Outside")])
        #expect(await home.heard.last.map { String(decoding: $0, as: UTF8.self) } == #"{"v":1,"type":"values"}"#)
        #expect(await home.timeouts.last == .some(HomeLink.valuesTryTime))

        // The result still travels, and the new command is still handed out.
        let verdict = try await link.sync(device: device, over: home)
        #expect(verdict.commands.map(\.id) == ["two"])
        let reports = json(await home.taken).last?["command_results"] as? [[String: Any]]
        #expect(reports?.map { $0["id"] as? String } == ["one"])
    }

    @Test func anOlderLibreWatchHasNoValuesAndAHomeOutOfReachIsNoAnswer() async throws {
        let scratch = try Scratch(), home = FakeHome(), time = now
        let link = try HomeLink(store: scratch.store, pairing: pairing, now: { time })
        await home.mark(nil)
        #expect(try await link.values(over: home) == [])
        await home.set(dead: ["outside.test", "inside.test"])
        #expect(try await link.values(over: home) == nil)
    }

    @Test func eachCommandIsDoneOnce() async throws {
        let scratch = try Scratch(), home = FakeHome(), time = now
        func link() throws -> HomeLink { try HomeLink(store: scratch.store, pairing: pairing, now: { time }) }
        let first = try link()
        _ = try await first.sync(device: device, over: home)
        await home.ask("one", expiresAt: now + 60)
        await home.ask("late", expiresAt: now - 1)
        #expect(try await first.sync(device: device, over: home).commands.map(\.id) == ["one"])
        // Still listed, not handed out again.
        #expect(try await first.sync(device: device, over: home).commands.isEmpty)

        try await first.finished("one", .done)
        await home.set(mood: [.lost, .lost])
        _ = try await first.sync(device: device, over: home)
        // A restart: the report is still there, the command is not done again.
        let second = try link()
        #expect(try await second.sync(device: device, over: home).commands.isEmpty)
        #expect(await home.commandsWaiting == 0)
        let reports = json(await home.taken).flatMap { $0["command_results"] as? [[String: Any]] ?? [] }
        #expect(Set(reports.map { "\($0["id"]!) \($0["status"]!)" }) == ["one done", "late expired"])

        // The app dies while doing one: it is reported as failed, not done again.
        await home.ask("two", expiresAt: now + 60)
        #expect(try await second.sync(device: device, over: home).commands.map(\.id) == ["two"])
        _ = try link()
        #expect(try await link().sync(device: device, over: home).commands.isEmpty)
        #expect(await home.commandsWaiting == 0)
        let last = json(await home.taken).last?["command_results"] as? [[String: Any]]
        #expect(last?.first?["status"] as? String == "failed")
    }
}
