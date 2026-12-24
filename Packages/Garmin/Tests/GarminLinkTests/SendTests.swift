import PretendGarmin
import Testing
import WatchLink
@testable import GarminLink

struct SendTests {
    private static let bytes = (0..<24_000).map { UInt8(truncatingIfNeeded: $0 * 7) }
    private static let route = OutgoingFile(.route, id: "one", bytes: bytes)
    private static let workout = OutgoingFile(.workout, id: "one", bytes: bytes)

    private func talk(_ file: OutgoingFile = SendTests.route, _ wire: Wire = Wire(),
                      prepare: (inout PretendGarmin) -> Void = { _ in })
        -> (events: [SendEvent], watch: PretendGarmin) {
        var wire = wire, watch = PretendGarmin(), phone = GarminConversation(phone: .test)
        prepare(&watch)
        phone.open(packetSize: 147, now: 0)
        _ = wire.run(&phone, &watch, seconds: 60)
        phone.sendFile(file)
        let events = wire.run(&phone, &watch, seconds: 600)
        #expect(phone.deadline == nil && !phone.hasPacket(now: 10_000), "an idle link must not wake the phone")
        return (events.compactMap { if case .file(let event) = $0 { event } else { nil } }, watch)
    }

    @Test(arguments: 0...10)
    func putsARouteOrAWorkoutOnTheWatch(seed: UInt64) {
        let wire = seed == 0 ? Wire() : Wire(lost: 0.1, doubled: 0.2, seed: seed)
        let (events, watch) = talk(seed.isMultiple(of: 2) ? Self.route : Self.workout, wire)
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

    @Test func eachKindGoesAsItsOwnKindOfFile() {
        let courses = talk(Self.workout) { $0.apps.takesCourses = false }
        #expect(courses.events.last == .sent(id: "one"))
        let workouts = talk(Self.workout) { $0.apps.takesWorkouts = false }
        #expect(workouts.events.last == .failed(id: "one", .refused(.place, code: 3, isOutright: false)))
    }

    @Test func oneAskedForWhileAnotherGoesFollowsIt() {
        var wire = Wire(), watch = PretendGarmin(), phone = GarminConversation(phone: .test)
        phone.open(packetSize: 147, now: 0)
        _ = wire.run(&phone, &watch, seconds: 60)
        let second = OutgoingFile(.workout, id: "two", bytes: [1, 2, 3])
        let third = OutgoingFile(.route, id: "three", bytes: [4])
        for file in [Self.route, second, third] { phone.sendFile(file) }
        #expect(phone.sendingFiles == ["one", "two", "three"])
        phone.cancelFile(id: "three")
        let events = wire.run(&phone, &watch, seconds: 600)
        #expect(events.compactMap { if case .file(.sent(let id)) = $0 { id } else { nil } } == ["one", "two"])
        #expect(watch.apps.files == [Self.route.bytes, second.bytes])
    }

    @Test func aCancelledOneIsNotSentAndTheNextStillGoes() {
        var wire = Wire(), watch = PretendGarmin(), phone = GarminConversation(phone: .test)
        phone.open(packetSize: 147, now: 0)
        _ = wire.run(&phone, &watch, seconds: 60)
        watch.apps.stallsAt = FileUpload.pieceSize
        phone.sendFile(Self.workout)
        _ = wire.run(&phone, &watch, seconds: 5)
        phone.cancelFile(id: "one")
        watch.apps.stallsAt = nil
        #expect(phone.sendingFiles.isEmpty)
        phone.sendFile(OutgoingFile(.route, id: "two", bytes: Self.bytes))
        let events = wire.run(&phone, &watch, seconds: 600)
        #expect(events.compactMap { if case .file(.sent(let id)) = $0 { id } else { nil } } == ["two"])
        #expect(watch.apps.files == [Self.bytes])
    }

    @Test func givesUpOnAWatchThatStopsAnswering() {
        let (events, _) = talk { $0.apps.stallsAt = FileUpload.pieceSize }
        #expect(events.last == .failed(id: "one", .silent(.piece)))
    }

    @Test(arguments: [false, true])
    func aLostLinkEndsItAndTheNextOneDeliversIt(isWorkout: Bool) {
        let file = isWorkout ? Self.workout : Self.route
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
        let isTaken = keeper.sendFile(file, now: now)
        #expect(isTaken)
        run { _, events in
            events.contains { if case .file(.sending(_, let share)) = $0 { share > 0.1 } else { false } }
        }
        keeper.dropped(now: now)
        events += keeper.takeEvents()
        #expect(events.contains(.file(.failed(id: "one", .interrupted))))
        let isTakenAway = keeper.sendFile(file, now: now)
        #expect(!isTakenAway)

        watch.apps.stallsAt = nil
        keeper.connected(now: now)
        keeper.channelsOpened(packetSize: 147, now: now)
        run { phase, _ in phase == .ready }
        let isTakenAgain = keeper.sendFile(file, now: now)
        #expect(isTakenAgain)
        run { _, events in events.contains(.file(.sent(id: "one"))) }
        #expect(events.contains(.file(.sent(id: "one"))) && watch.apps.files == [file.bytes])
    }
}
