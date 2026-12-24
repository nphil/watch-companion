import PretendGarmin
import Testing
import WatchLink
@testable import GarminLink

struct RouteTests {
    private static let route = RouteFile(id: "one", bytes: (0..<24_000).map { UInt8(truncatingIfNeeded: $0 * 7) })

    private func talk(_ wire: Wire = Wire(), prepare: (inout PretendGarmin) -> Void = { _ in })
        -> (events: [RouteEvent], watch: PretendGarmin) {
        var wire = wire, watch = PretendGarmin(), phone = GarminConversation(phone: .test)
        prepare(&watch)
        phone.open(packetSize: 147, now: 0)
        _ = wire.run(&phone, &watch, seconds: 60)
        phone.sendRoute(Self.route)
        let events = wire.run(&phone, &watch, seconds: 600)
        #expect(phone.deadline == nil && !phone.hasPacket(now: 10_000), "an idle link must not wake the phone")
        return (events.compactMap { if case .route(let event) = $0 { event } else { nil } }, watch)
    }

    @Test(arguments: 0...10)
    func putsARouteOnTheWatch(seed: UInt64) {
        let wire = seed == 0 ? Wire() : Wire(lost: 0.1, doubled: 0.2, seed: seed)
        let (events, watch) = talk(wire)
        #expect(watch.apps.files == [Self.route.bytes])
        #expect(events.last == .sent(id: "one"))
        let shares = events.compactMap { if case .sending(_, let share) = $0 { share } else { nil } }
        #expect(shares.first == 0 && shares.last == 1 && shares == shares.sorted() && shares.count > 4)
    }

    @Test func saysWhereTheWatchRefused() {
        let place = talk { $0.apps.takesCourses = false }
        #expect(place.events.last == .failed(id: "one", .refused(.place, code: 3, isOutright: false)))
        let start = talk { $0.apps.startStatus = 2 }
        #expect(start.events.last == .failed(id: "one", .refused(.start, code: 2, isOutright: false)))
        let piece = talk { $0.apps.alwaysComplains = true }
        #expect(piece.events.last == .failed(id: "one", .refused(.piece, code: 1, isOutright: false)))
        #expect(piece.watch.apps.files.isEmpty)
    }

    @Test func givesUpOnAWatchThatStopsAnswering() {
        let (events, _) = talk { $0.apps.stallsAt = FileUpload.pieceSize }
        #expect(events.last == .failed(id: "one", .silent(.piece)))
    }

    @Test func aLostLinkEndsItAndTheNextOneDeliversIt() {
        var keeper = LinkKeeper.test(), watch = PretendGarmin(), now = 0.0
        keeper.radio(isOn: true)
        keeper.start()
        keeper.connected(now: now)
        keeper.channelsOpened(packetSize: 147, now: now)
        var events: [WatchEvent] = []
        func run(until isOver: (LinkKeeper.Phase, [WatchEvent]) -> Bool) {
            for _ in 0..<20_000 where !isOver(keeper.phase, events) {
                while let packet = keeper.nextPacket(now: now) { watch.receive(packet.bytes, now: now) }
                while let packet = watch.nextPacket(now: now) { keeper.receive(Packet(packet), now: now) }
                events += keeper.takeEvents()
                now += 0.05
            }
        }
        run { phase, _ in phase == .ready }
        watch.apps.stallsAt = FileUpload.pieceSize
        let isTaken = keeper.sendRoute(Self.route, now: now)
        #expect(isTaken)
        run { _, events in events.contains { if case .route(.sending(_, let share)) = $0 { share > 0.1 } else { false } } }
        keeper.dropped(now: now)
        events += keeper.takeEvents()
        #expect(events.contains(.route(.failed(id: "one", .interrupted))))
        let isTakenAway = keeper.sendRoute(Self.route, now: now)
        #expect(!isTakenAway)

        watch.apps.stallsAt = nil
        keeper.connected(now: now)
        keeper.channelsOpened(packetSize: 147, now: now)
        run { phase, _ in phase == .ready }
        let isTakenAgain = keeper.sendRoute(Self.route, now: now)
        #expect(isTakenAgain)
        run { _, events in events.contains(.route(.sent(id: "one"))) }
        #expect(events.contains(.route(.sent(id: "one"))) && watch.apps.files == [Self.route.bytes])
    }
}
