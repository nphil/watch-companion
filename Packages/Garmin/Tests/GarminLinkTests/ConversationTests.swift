import Foundation
import PretendGarmin
import Testing
import WatchLink
@testable import GarminLink

struct ConversationTests {
    private func meet(_ options: LinkOptions = .init(), wire: Wire = Wire(), seconds: Double = 60,
                      then more: (inout GarminConversation, inout PretendGarmin) -> Void = { _, _ in })
        -> (events: [WatchEvent], watch: PretendGarmin, phone: GarminConversation) {
        var wire = wire, watch = PretendGarmin()
        var phone = GarminConversation(phone: .test, options: options)
        phone.open(packetSize: 147, now: 0)
        var events = wire.run(&phone, &watch, seconds: seconds)
        more(&phone, &watch)
        events += wire.run(&phone, &watch, seconds: seconds)
        return (events, watch, phone)
    }

    @Test func introducesItselfAndReadsTheBattery() {
        let (events, watch, phone) = meet()
        let profile = PretendGarmin.Profile.instinct3Solar
        #expect(events == [.identified(profile.identity), .ready, .battery(Battery(percent: 86))])
        #expect(phone.features == WatchFeatures(bits: profile.features))
        #expect(phone.deadline == nil && watch.deadline == nil, "an idle link must not wake the phone")
        #expect(watch.time != nil)
        #expect(!watch.heard.contains { $0.kind == .systemEvent && $0.payload.first == SystemEvent.pairComplete.rawValue })
    }

    @Test func endsTheWatchsSetupScreenAfterPairing() {
        var options = LinkOptions()
        options.isFirstPairing = true
        let told = meet(options).watch.heard.filter { $0.kind == .systemEvent }.compactMap(\.payload.first)
        #expect(told == [16, 8, 4, 0, 14])
    }

    @Test(arguments: 1...40)
    func survivesABadLink(seed: UInt64) {
        let (events, _, _) = meet(wire: Wire(lost: 0.1, doubled: 0.2, seed: seed), seconds: 300)
        #expect(events == meet().events)
    }

    /// When half of everything is lost it may give up, but it never reports anything twice, wrong or out of order.
    @Test(arguments: 1...40)
    func staysHonestOnAnImpossibleLink(seed: UInt64) {
        var (events, _, phone) = meet(wire: Wire(lost: 0.5, doubled: 0.2, seed: seed), seconds: 300)
        if case .failed = events.last { events.removeLast() }
        #expect(events == Array(meet().events.prefix(events.count)))
        #expect(phone.deadline == nil, "finished or given up, not stuck")
        phone.open(packetSize: 147, now: 1000)
        var (wire, watch) = (Wire(), PretendGarmin())
        #expect(wire.run(&phone, &watch, seconds: 2000) == meet().events, "the next attempt starts clean")
    }

    @Test func answersEverythingTheWatchAsks() {
        let unknown = Message.Kind(rawValue: 5014)
        let (_, watch, _) = meet { _, watch in
            watch.say(unknown, [1])
            watch.say(.notificationSubscription, [1, 0])
            watch.say(.deviceInformation, [1])
            watch.ask(Fields().with(13, Fields().with(3, Fields().with(1, 0))))
            watch.ask(Fields().with(27, Fields().with(1, Fields())))
        }
        let answers = watch.heard.suffix(6).map(\.payload)
        #expect(answers[answers.startIndex + 0] == [0x96, 0x13, 2], "not supported")
        #expect(answers[answers.startIndex + 1] == [0xAC, 0x13, 0, 1, 1, 0], "not through the app")
        #expect(answers[answers.startIndex + 2] == [0xA0, 0x13, 1], "damaged")
        #expect(answers[answers.startIndex + 3] == [0xB3, 0x13, 0])
        #expect(answers[answers.startIndex + 4].suffix(6) == [0x6A, 4, 0x22, 2, 8, 2], "no position")
        #expect(answers[answers.startIndex + 5].suffix(2) == [1, 100], "unknown request")
    }

    @Test func asksForTheLevelWhenTheBatteryChanged() {
        let (events, _, _) = meet { _, watch in
            watch.profile.batteryPercent = 41
            watch.ask(Fields().with(8, Fields().with(1, Fields().with(1, 2))))
        }
        #expect(events.last == .battery(Battery(percent: 41)))
    }

    @Test func everySyncReadsTheBattery() {
        let (events, _, _) = meet { phone, watch in
            watch.profile.batteryPercent = 82  // it says nothing about it
            phone.startSync(marksSynced: false, wish: { _ in .ignore }, now: 60)
        }
        #expect(events.contains(.battery(Battery(percent: 82))))
    }

    @Test func makesTheWatchRingAndStops() {
        let (events, watch, _) = meet { phone, _ in phone.findWatch(seconds: 20) }
        #expect(events.last == .find(.ringing))
        #expect(watch.ringing == 20)

        let stopped = meet { phone, watch in
            phone.findWatch(seconds: 20)
            var wire = Wire()
            _ = wire.run(&phone, &watch, seconds: 5)
            phone.stopFinding()
        }
        #expect(stopped.events.last == .find(.stopped))
        #expect(stopped.watch.ringing == nil)

        let refused = meet { phone, watch in
            watch.canRing = false
            phone.findWatch(seconds: 20)
        }
        #expect(refused.events.last == .find(.failed))
    }

    @Test func ringsThePhoneWhenTheWatchLooksForIt() {
        let (events, watch, _) = meet { _, watch in watch.findPhone(seconds: 30) }
        #expect(events.last == .ringPhone(seconds: 30))
        #expect(watch.heard.last?.kind == .answer)
        #expect(watch.heard.last?.payload == [0xAF, 0x13, 0], "the plain acknowledgement")
    }

    @Test func stopsRingingThePhoneWhenTheWatchCancels() {
        let (events, watch, _) = meet { phone, watch in
            watch.findPhone(seconds: 30)
            var wire = Wire()
            _ = wire.run(&phone, &watch, seconds: 5)
            watch.stopFindingPhone()
        }
        #expect(events.last == .stopRingingPhone)
        #expect(watch.heard.last?.payload == [0xB0, 0x13, 0])
    }

    @Test func passesOnASecondRequestWhileTheFirstRuns() {
        let (events, _, _) = meet { _, watch in
            watch.findPhone(seconds: 20)
            watch.findPhone(seconds: 30)
        }
        #expect(events.suffix(2) == [.ringPhone(seconds: 20), .ringPhone(seconds: 30)])
    }

    /// Nothing says stop when the link goes: the phone's own time limit ends the ringing.
    @Test func leavesThePhoneRingingWhenTheLinkIsLost() {
        let (events, _, _) = meet { phone, watch in
            watch.findPhone(seconds: 30)
            var wire = Wire()
            _ = wire.run(&phone, &watch, seconds: 5)
            watch.closeConversation()
        }
        #expect(events.last == .failed(.closedByWatch))
        #expect(!events.contains(.stopRingingPhone))
    }

    @Test(arguments: 1...20)
    func ringsOnceOverABadLink(seed: UInt64) {
        let (events, _, _) = meet(wire: Wire(lost: 0.1, doubled: 0.2, seed: seed), seconds: 300) { _, watch in
            watch.findPhone(seconds: 30)
        }
        #expect(events.filter { $0 == .ringPhone(seconds: 30) }.count == 1)
    }

    @Test func reportsWhenTheWatchEndsIt() {
        let (events, _, phone) = meet { _, watch in watch.closeConversation() }
        #expect(events.last == .failed(.closedByWatch))
        #expect(phone.deadline == nil)
    }

    @Test func givesUpWhenNobodyAnswers() {
        var phone = GarminConversation(phone: .test)
        phone.open(packetSize: 147, now: 100)
        #expect(phone.nextPacket(now: 100)?.bytes.prefix(2) == [0, 5])
        #expect(phone.nextPacket(now: 100) == nil)
        #expect(phone.deadline == 120)
        #expect(phone.nextPacket(now: 120) == nil)
        #expect(phone.takeEvents() == [.failed(.noIntroduction)])
        #expect(phone.deadline == nil)
    }

    @Test func neverCrashesOnNoise() {
        var dice = Dice(3)
        for _ in 0..<300 {
            var (_, watch, phone) = meet(seconds: 1)
            for _ in 0..<40 {
                let size = Int.random(in: 0...30, using: &dice)
                phone.receive(Packet((0..<size).map { _ in [0, 1, 0x90, 0xFF, .random(in: 0...255, using: &dice)].randomElement(using: &dice)! }), now: 2)
                let kind = Message.Kind(rawValue: .random(in: 5000...5110, using: &dice))
                watch.say(kind, (0..<size).map { _ in .random(in: 0...255, using: &dice) })
            }
            var wire = Wire()
            _ = wire.run(&phone, &watch, seconds: 100)
        }
    }

    /// A long message in both directions travels in pieces.
    @Test func carriesLongStructuredMessages() throws {
        let long = String(repeating: "abcdefghij", count: 200)
        var sender = StructuredExchange(), receiver = StructuredExchange()
        var next: [UInt8]? = sender.begin(Fields().with(1, long).bytes).payload, pieces = 0
        var whole: [UInt8]?
        while let payload = next {
            pieces += 1
            var reader = ByteReader(payload)
            let piece = try StructuredExchange.Piece(.structuredRequest, &reader)
            #expect(whole == nil)
            whole = receiver.collect(piece)
            var receipt = ByteReader(piece.receipt(.kept))
            next = sender.nextPiece(of: .structuredRequest, after: try StructuredExchange.Receipt(&receipt))
        }
        #expect(pieces == 6)
        #expect(whole.flatMap { Fields($0[...]) }?.text(1) == long)
    }
}

struct PhoneTimeTests {
    private func answer(_ iso: String, _ zone: String) throws -> PhoneTime {
        PhoneTime(at: try #require(ISO8601DateFormatter().date(from: iso)), in: try #require(TimeZone(identifier: zone)))
    }

    /// The values the watch accepted in the recording of 2026-12-15.
    @Test func matchesTheRecordingInWinter() throws {
        let time = try answer("2026-12-15T23:22:44Z", "America/New_York")
        #expect(time.now == 0x4584_7FC4 && time.offset == -18000)
        #expect(time.summerEnds == 0x4732_A5E0 && time.summerStarts == 0x45F8_EEF0)
    }

    @Test func namesTheRightChangeInSummer() throws {
        let time = try answer("2026-07-01T12:00:00Z", "America/New_York")
        #expect(time.offset == -14400)
        #expect(PhoneTime.date(time.summerEnds) == ISO8601DateFormatter().date(from: "2026-11-01T06:00:00Z"))
        #expect(PhoneTime.date(time.summerStarts) == ISO8601DateFormatter().date(from: "2027-03-14T07:00:00Z"))
    }

    @Test func leavesTheChangesOutWhereThereAreNone() throws {
        let time = try answer("2026-07-01T12:00:00Z", "Asia/Kolkata")
        #expect(time.offset == 19800 && time.summerEnds == 0 && time.summerStarts == 0)
    }
}
