import PretendGarmin
import Testing
import WatchLink
@testable import GarminLink

private extension WatchPiece {
    /// Where the pretend watch lists the file: one after the number in its name.
    var index: UInt16 { UInt16(name.split(separator: "-").last!.prefix { $0 != "." })! + 1 }
}

struct FileSyncTests {
    private static func content(_ size: Int, _ seed: Int) -> [UInt8] {
        (0..<size).map { UInt8(truncatingIfNeeded: ($0 &* 31 ^ $0 >> 7) &+ seed) }
    }

    /// Sizes around the length of one piece, an empty file, and one that takes a while.
    private static let files: [PretendGarmin.File] = [
        .init(index: 1, kind: .metrics, stamp: 100, bytes: content(417, 1)),
        .init(index: 4, kind: .monitoring, stamp: 101, bytes: content(3969, 2)),
        .init(index: 5, kind: .monitoring, stamp: 102, bytes: content(3970, 3)),
        .init(index: 6, kind: .changes, stamp: 103, bytes: []),
        .init(index: 9, kind: .activity, stamp: 104, bytes: content(60_000, 4)),
    ]

    private struct Run {
        var events: [WatchEvent] = []
        var received: [UInt16: [UInt8]] = [:]
        var watch: PretendGarmin
        var phone: GarminConversation

        var sync: [SyncEvent] { events.compactMap { if case .sync(let event) = $0 { event } else { nil } } }

        var requests: [(index: UInt8, offset: Int)] {
            watch.heard.filter { $0.kind == .download }.map {
                ($0.payload[0], $0.payload[2..<6].reversed().reduce(0) { $0 << 8 | Int($1) })
            }
        }

        var marked: [UInt8] { watch.heard.filter { $0.kind == .fileFlags }.map { $0.payload[0] } }
    }

    private func run(_ watch: PretendGarmin, wire: Wire = Wire(), marks: Bool = false, seconds: Double = 600,
                     resuming: FileSync.Partial? = nil, isSafe: Bool = true,
                     wish: @escaping @Sendable (WatchPiece) -> PieceWish = { _ in .fetch }) -> Run {
        var wire = wire, watch = watch, received: [UInt16: [UInt8]] = [:]
        var phone = GarminConversation(phone: .test)
        phone.unfinished = resuming
        phone.open(packetSize: 147, now: 0)
        let events = wire.run(&phone, &watch, seconds: seconds) { phone, event, now in
            switch event {
            case .ready:
                phone.startSync(marksSynced: marks, wish: wish, now: now)
            case .sync(.received(let file, let bytes)):
                received[file.index] = bytes
                phone.stored(isSafe, now: now)
            default:
                break
            }
        }
        return Run(events: events, received: received, watch: watch, phone: phone)
    }

    private func watch(_ files: [PretendGarmin.File] = files) -> PretendGarmin {
        var watch = PretendGarmin()
        watch.files = files
        return watch
    }

    @Test(arguments: [0, 0.05, 0.1], [1, 2, 3] as [UInt64])
    func fetchesEveryFileUnchanged(lost: Double, seed: UInt64) {
        let run = run(watch(), wire: Wire(lost: lost, doubled: lost, seed: seed))
        #expect(run.received == Dictionary(uniqueKeysWithValues: Self.files.map { ($0.file.index, $0.bytes) }))
        #expect(run.sync.first == .started(Self.files.map(\.file.piece)))
        #expect(run.sync.last == .finished)
        #expect(run.marked.isEmpty, "a trial leaves no trace on the watch")
        #expect(run.phone.deadline == nil && !run.phone.isSyncing)
        #expect(run.watch.heard.last == Message(.systemEvent, [SystemEvent.syncComplete.rawValue, 0]))
    }

    /// Its reports of apps that crashed and of forced restarts, but none of its other files.
    @Test func offersWhatWentWrongFirst() {
        let others: [PretendGarmin.File] = [
            .init(index: 11, kind: .init(type: 255, subtype: 247), stamp: 110, bytes: Self.content(90, 5)),
            .init(index: 12, kind: .appFault, stamp: 111, bytes: Self.content(5000, 6)),
            .init(index: 13, kind: .restart, stamp: 112, bytes: Self.content(300, 7)),
        ]
        let run = run(watch(Self.files + others))
        guard case .started(let pieces) = run.sync.first else { Issue.record("no list"); return }
        #expect(pieces.map(\.isFault) == [true, true, false, false, false, false, false])
        #expect(pieces.prefix(2).map(\.name) == ["255-244-111-11.log", "255-245-112-12.log"])
        #expect(run.received[12] == others[1].bytes && run.received[13] == others[2].bytes && run.received[11] == nil)
    }

    /// Those fetched, then the one stored before. The activity stays as it is, for the maker's app.
    @Test func marksOnlyWhatIsSafelyStored() {
        let wish: @Sendable (WatchPiece) -> PieceWish = { $0.index == 4 ? .have : $0.index == 6 ? .ignore : .fetch }
        #expect(run(watch(), marks: true, wish: wish).marked == [1, 5, 4])
        #expect(run(watch(), marks: true, isSafe: false, wish: wish).marked == [4])
        let again = run(run(watch(), marks: true, wish: wish).watch, marks: true, wish: { $0.isSynced ? .have : .ignore })
        #expect(again.marked == [1, 5, 4], "nothing is marked twice")
    }

    /// The watch hides new health files behind 75 that nobody marked: on 23 December 2026 the day's heart rate ended there.
    @Test func bringsBackWhatTheWatchHid() {
        let files: [PretendGarmin.File] = (1...130).map { (i: Int) -> PretendGarmin.File in
            let kind: WatchFile.Kind = i % 10 == 0 ? .device : .monitoring
            return PretendGarmin.File(index: UInt16(i), kind: kind, stamp: UInt32(1000 + i), bytes: Self.content(300, i))
        }
        var full = watch(files)
        full.mostUnmarked = 75
        let health = files.filter { $0.file.kind == .monitoring }.map(\.file)
        let stored = Set((health.prefix(75) + files.map(\.file).filter { $0.kind == .device }).map(\.piece.name))
        let wish: @Sendable (WatchPiece) -> PieceWish = { stored.contains($0.name) ? .have : .fetch }
        #expect(run(full, wish: wish).received.isEmpty, "without marking they never come")

        let first = run(full, marks: true, wish: wish)
        #expect(first.received.keys.sorted() == health.dropFirst(75).map(\.index))
        #expect(first.marked.count == FileSync.mostOld + health.count - 75)
        #expect(first.marked.prefix(3) == [1, 2, 3] && !first.marked.contains(10))
        #expect(first.sync.contains(.marked(FileSync.mostOld)) && first.sync.last == .finished)
        #expect(first.sync.filter { $0 == .finished }.count == 1 && !first.phone.isSyncing)
        // The next sync marks the rest, and then there is nothing left to do.
        let second = run(first.watch, marks: true, wish: { $0.isSynced ? .ignore : .have })
        #expect(second.received.isEmpty && second.watch.files.allSatisfy(\.file.isSynced))
    }

    /// Everything is fetched by then, so a watch that says nothing to a mark does not spoil the sync.
    @Test func finishesWhenAMarkIsNotAnswered() {
        var deaf = watch()
        deaf.ignoresMarks = true
        let done = run(deaf, marks: true, wish: { $0.index == 4 ? .have : .fetch })
        #expect(done.received.count == 4 && done.sync.last == .finished && !done.phone.isSyncing)
    }

    /// A long hike takes minutes to fetch; a lost link must not start it again.
    @Test func goesOnWhereALostLinkStopped() throws {
        let partial = try #require(cutOffHalfway())
        #expect(partial.bytes.count > 30_000 && partial.bytes.count < 60_000)

        let second = run(self.watch(), resuming: partial, wish: { $0.index == 9 ? .fetch : .have })
        #expect(second.received[9] == Self.files[4].bytes)
        #expect(second.requests.map(\.offset) == [0, partial.bytes.count])

        var old = self.watch()
        old.canResume = false
        let third = run(old, resuming: partial, wish: { $0.index == 9 ? .fetch : .have })
        #expect(third.received[9] == Self.files[4].bytes)
        #expect(third.requests.map(\.offset) == [0, partial.bytes.count, 0])
    }

    private func cutOffHalfway() -> FileSync.Partial? {
        var phone = GarminConversation(phone: .test), watch = watch(), now = 0.0
        phone.open(packetSize: 147, now: now)
        while (phone.unfinished?.bytes.count ?? 0) <= 30_000 {
            now += 0.001
            while let packet = phone.nextPacket(now: now) { watch.receive(packet.bytes, now: now) }
            while let packet = watch.nextPacket(now: now) { phone.receive(Packet(packet), now: now) }
            for event in phone.takeEvents() where event == .ready {
                phone.startSync(marksSynced: false, wish: { $0.index == 9 ? .fetch : .ignore }, now: now)
            }
        }
        return phone.unfinished
    }

    @Test func leavesOutWhatTheWatchRefuses() {
        var watch = watch()
        watch.refuses = [5]
        let run = run(watch)
        #expect(run.received.keys.sorted() == [1, 4, 6, 9])
        #expect(run.sync.contains(.skipped(Self.files[2].file.piece)))
        #expect(run.sync.last == .finished)
    }

    @Test func neverKeepsADamagedFile() {
        var watch = watch()
        watch.damages = [5]
        let run = run(watch)
        #expect(run.received.keys.sorted() == [1, 4, 6, 9])
        #expect(run.sync.last == .finished)
    }

    @Test func givesUpWhenTheWatchStopsSending() {
        var watch = watch()
        watch.stallsOn = 5
        let run = run(watch)
        #expect(run.sync.last == .failed)
        #expect(run.received.keys.sorted() == [1, 4])
        #expect(!run.events.contains { if case .failed = $0 { true } else { false } }, "the conversation goes on")
        #expect(run.phone.deadline == nil && !run.phone.isSyncing)
    }

    @Test func reportsACutOffSyncOnce() {
        var keeper = LinkKeeper.test(), watch = watch(), now = 0.0, events: [WatchEvent] = []
        keeper.start()
        keeper.radio(isOn: true)
        keeper.connected(now: now)
        keeper.channelsOpened(packetSize: 147, now: now)
        while !events.contains(where: { if case .sync(.progress(_, let bytes)) = $0 { bytes > 20_000 } else { false } }) {
            now += 0.001
            while let packet = keeper.nextPacket(now: now) { watch.receive(packet.bytes, now: now) }
            while let packet = watch.nextPacket(now: now) { keeper.receive(Packet(packet), now: now) }
            let new = keeper.takeEvents()
            if new.contains(.ready) { keeper.startSync(marksSynced: false, wish: { $0.index == 9 ? .fetch : .ignore }, now: now) }
            events += new
        }
        keeper.dropped(now: now)
        #expect(keeper.takeEvents() == [.sync(.failed)])
    }
}
