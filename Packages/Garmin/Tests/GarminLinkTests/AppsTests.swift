import PretendGarmin
import Testing
import WatchLink
@testable import GarminLink

struct AppsTests {
    static let id = "00112233445566778899aabbccddeeff"

    /// An app file of about `size` bytes: header, the section with its ID and kind, code, end.
    static func file(size: Int = 20_000, kind: UInt8 = 1, mark: UInt8 = 7, id: [UInt8] = (0..<16).map { $0 * 17 }) -> [UInt8] {
        let entry = id + Array(repeating: 0, count: 19) + [kind]
        return section(0xD000_D00D, Array(repeating: 0, count: 33)) + section(0x6060_C0DE, [0, 1] + entry)
            + section(0xC0DE_BABE, Array(repeating: mark, count: size)) + section(0, [])
    }

    private static func section(_ mark: UInt32, _ content: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.append(little: mark.byteSwapped)
        out.append(little: UInt32(content.count).byteSwapped)
        return out + content
    }

    private static let app = AppPackage(id: id, bytes: file())

    private func talk(_ wire: Wire = Wire(), prepare: (inout PretendGarmin) -> Void = { _ in },
                      react: (inout GarminConversation, WatchEvent, Double) -> Void = { _, _, _ in },
                      _ ask: (inout GarminConversation) -> Void) -> (events: [AppsEvent], watch: PretendGarmin) {
        var wire = wire, watch = PretendGarmin(), phone = GarminConversation(phone: .test)
        prepare(&watch)
        phone.open(packetSize: 147, now: 0)
        _ = wire.run(&phone, &watch, seconds: 60)
        ask(&phone)
        let events = wire.run(&phone, &watch, seconds: 600, react: react)
        #expect(phone.deadline == nil && !phone.hasPacket(now: 10_000), "an idle link must not wake the phone")
        return (events.compactMap { if case .apps(let event) = $0 { event } else { nil } }, watch)
    }

    private func shares(_ events: [AppsEvent]) -> [Double] {
        events.compactMap { if case .sending(Self.id, let share) = $0 { share } else { nil } }
    }

    private func end(_ events: [AppsEvent]) -> AppsEvent? {
        events.last { if case .list = $0 { false } else { true } }
    }

    @Test func listsWhatIsThere() {
        let events = talk { $0.askApps() }.events
        guard case .list(let list)? = events.first else { Issue.record("no list"); return }
        #expect(events.count == 1 && list.freeBytes == 19_467_514 && list.freePlaces == 25)
        #expect(list.apps.map(\.name) == ["Hike", "Trails", "Trio"])
        #expect(list.apps.map(\.isBuiltIn) == [true, false, false])
        #expect(list.apps.map(\.version) == [nil, 122, 2])
        #expect(list.apps.map(\.kind) == [.app, .app, .face])
        #expect(list.apps[1].id == String(repeating: "02", count: 16) && list.apps[1].bytes == 105_269)
    }

    @Test(arguments: 0...20)
    func putsAnAppOnTheWatch(seed: UInt64) {
        let wire = seed == 0 ? Wire() : Wire(lost: 0.1, doubled: 0.2, seed: seed)
        let (events, watch) = talk(wire) { $0.install(Self.app) }
        #expect(watch.apps.files == [Self.app.bytes])
        #expect(end(events) == .installed(id: Self.id))
        let shares = shares(events)
        #expect(shares.first == 0 && shares.last == 1 && shares == shares.sorted() && shares.count > 4)
        guard case .list(let list)? = events.last(where: { if case .list = $0 { true } else { false } }) else { return }
        #expect(list.apps.last?.id == Self.id && list.apps.last?.version == nil && list.apps.last?.isBuiltIn == false)
    }

    /// On a link that loses a quarter it may give up, but never says that something arrived that did not.
    @Test(arguments: 1...40)
    func staysHonestOnAnImpossibleLink(seed: UInt64) {
        let (events, watch) = talk(Wire(lost: 0.25, doubled: 0.2, seed: seed)) { $0.install(Self.app) }
        if watch.apps.files.isEmpty {
            #expect(end(events) == .failed(id: Self.id, .interrupted) || events.isEmpty)
        } else {
            #expect(watch.apps.files == [Self.app.bytes])
        }
        #expect(!events.contains(.installed(id: Self.id)) || watch.apps.files == [Self.app.bytes])
    }

    @Test func putsANewerOneInItsPlace() {
        let newer = AppPackage(id: Self.id, bytes: Self.file(size: 9000, mark: 8))
        let (events, watch) = talk {
            $0.install(Self.app)
            $0.install(AppPackage(id: String(repeating: "ff", count: 16),
                                  bytes: Self.file(mark: 9, id: Array(repeating: 0xFF, count: 16))))
            $0.install(newer)  // while the first still waits
        }
        #expect(watch.apps.files.last == newer.bytes && watch.apps.files.count == 2)
        #expect(events.contains(.installed(id: Self.id)))
        #expect(watch.apps.installed.filter { $0.name == "New" }.map(\.bytes) == [20_103, newer.bytes.count])

        // The old version stays in the list for a moment: that is not the new one yet.
        let update = talk(prepare: {
            var old = $0.apps.installed[1]
            (old.id, old.bytes) = ((0..<16).map { UInt8($0 * 17) }, 5000)
            $0.apps.installed.append(old)
            $0.apps.looksUntilListed = 4
        }) { $0.install(newer) }
        let lists = update.events.compactMap { if case .list(let list) = $0 { list } else { nil } }
        #expect(lists.map { $0.apps.last?.bytes } == [5000, 5000, 5000, newer.bytes.count])
        #expect(update.events.last == .installed(id: Self.id))
    }

    @Test func saysWhyItFailed() {
        func failure(_ prepare: (inout PretendGarmin) -> Void) -> AppsEvent? {
            end(talk(prepare: prepare) { $0.install(Self.app) }.events)
        }
        #expect(failure { $0.apps.freeBytes = 100 } == .failed(id: Self.id, .noRoom))
        #expect(failure { $0.apps.freePlaces = 0 } == .failed(id: Self.id, .noPlace))
        #expect(failure { $0.apps.takesFiles = false } == .failed(id: Self.id, .refused))
        #expect(failure { $0.apps.alwaysComplains = true } == .failed(id: Self.id, .refused))
        #expect(failure { $0.apps.stallsAt = FileUpload.pieceSize } == .failed(id: Self.id, .interrupted))
        #expect(failure { $0.apps.looksUntilListed = 100 } == .failed(id: Self.id, .missing))
        #expect(failure { $0.apps.answers = false } == .failed(id: Self.id, .missing))
    }

    @Test func sendsAgainWhatTheWatchDidNotLike() {
        let (events, watch) = talk(prepare: {
            $0.apps.complaints = [0: 3, FileUpload.pieceSize: 1, FileUpload.pieceSize * 2: 4]
        }) { $0.install(Self.app) }
        #expect(watch.apps.files == [Self.app.bytes] && end(events) == .installed(id: Self.id))
        #expect(shares(events) == shares(events).sorted())
    }

    @Test func canBeCancelled() {
        let waiting = talk { $0.install(Self.app); $0.cancelInstall(id: Self.id) }
        #expect(waiting.events == [.failed(id: Self.id, .cancelled)] && waiting.watch.apps.files.isEmpty)

        let underWay = talk(react: { phone, event, _ in
            if case .apps(.sending(_, let share)) = event, share > 0.3, share < 1 { phone.cancelInstall(id: Self.id) }
        }) { $0.install(Self.app) }
        #expect(end(underWay.events) == .failed(id: Self.id, .cancelled) && underWay.watch.apps.files.isEmpty)
        #expect(underWay.watch.heard.last { $0.kind == .systemEvent }?.payload.first == SystemEvent.syncFailed.rawValue)

        let tooLate = talk(react: { phone, event, _ in
            if case .apps(.sending(_, 1)) = event { phone.cancelInstall(id: Self.id) }
        }) { $0.install(Self.app) }
        #expect(end(tooLate.events) == .installed(id: Self.id))
    }

    /// Reading the watch and sending to it never overlap, and neither is forgotten.
    @Test func takesTurnsWithASync() {
        let file = PretendGarmin.File(index: 9, kind: .monitoring, stamp: 1, bytes: Array(repeating: 1, count: 9000))
        /// A sync is asked for before an app, and again while that is on its way.
        func turns(cancels: Bool = false, _ prepare: (inout PretendGarmin) -> Void = { _ in }) -> [String] {
            var order: [String] = []
            let watch = talk(prepare: { $0.files = [file]; prepare(&$0) }, react: { phone, event, now in
                switch event {
                case .sync(.received): phone.stored(true, now: now)
                case .sync(.finished): order.append("sync")
                case .apps(.sending(_, 0)):
                    order.append("app")
                    phone.startSync(marksSynced: false, wish: { _ in .fetch }, now: now)
                    if cancels { phone.cancelInstall(id: Self.id) }
                case .apps(.installed): order.append("installed")
                case .apps(.failed): order.append("failed")
                default: break
                }
            }) {
                $0.startSync(marksSynced: false, wish: { _ in .fetch }, now: 60)
                $0.install(Self.app)
            }.watch
            // The watch hears how the app ended before the next sync begins.
            let told = watch.heard.filter { $0.kind == .systemEvent }.compactMap(\.payload.first)
            let isInOrder = told.last == SystemEvent.syncComplete.rawValue
            return isInOrder ? order : order + ["told too late"]
        }
        #expect(turns() == ["sync", "app", "installed", "sync"])
        #expect(turns(cancels: true) == ["sync", "app", "failed", "sync"])
        #expect(turns { $0.apps.takesFiles = false } == ["sync", "app", "failed", "sync"])
        #expect(turns { $0.apps.stallsAt = FileUpload.pieceSize } == ["sync", "app", "failed", "sync"])
        #expect(turns { $0.apps.looksUntilListed = 100 } == ["sync", "app", "failed", "sync"])
    }

    @Test func removesAndOpens() {
        let trails = WatchApp(id: String(repeating: "02", count: 16), kind: .app, name: "Trails", bytes: 0)
        let (events, watch) = talk {
            $0.openApp(id: trails.id)
            $0.removeApp(trails)
            $0.openApp(id: trails.id + "")  // the same question again is asked once
            $0.removeApp(WatchApp(id: "01", kind: .app, name: "Hike", bytes: 0, isBuiltIn: true))
            $0.askApps()
        }
        #expect(watch.apps.opened == [trails.id] && !watch.apps.installed.contains { $0.name == "Trails" })
        #expect(events.filter { $0 == .opened(id: trails.id) }.count == 1 && events.contains(.removed(id: trails.id)))
        #expect(events.contains(.notRemoved(id: "01")))
        let gone = talk { $0.openApp(id: "00"); $0.removeApp(WatchApp(id: "00", kind: .app, name: "", bytes: 0)) }.events
        #expect(gone == [.notOpened(id: "00"), .notRemoved(id: "00")])
        let silent = talk(prepare: { $0.apps.answers = false }) { $0.openApp(id: trails.id); $0.askApps() }.events
        #expect(silent == [.notOpened(id: trails.id)])
    }

    @Test(arguments: 0...8)
    func tellsAnAppAndReadsWhatItSays(seed: UInt64) {
        let trio = String(repeating: "03", count: 16), face = String(repeating: "TkYB", count: 900)
        let wire = seed == 0 ? Wire() : Wire(lost: 0.1, doubled: 0.2, seed: seed)
        // The app says what it shows in the same place.
        let (events, watch) = talk(wire, prepare: {
            $0.apps.hears = { ["face": "", "shown": "deco.\($0["face"]?.count ?? 0)"] }
        }) {
            $0.tellApp(id: trio, ["face": "old"])
            $0.tellApp(id: trio, ["face": face])
            $0.askOptions(id: trio)
        }
        let wanted: [AppsEvent] = [.told(id: trio, true), .options(id: trio, ["face": "", "shown": "deco.3600"])]
        #expect(events == wanted)
        #expect(watch.apps.options.count == 1)
    }

    @Test func tellsNobodyWhoIsNotThere() {
        let gone = String(repeating: "0a", count: 16)
        let wanted: [AppsEvent] = [.told(id: gone, false)]
        for answers in [true, false] {
            let events = talk(prepare: { $0.apps.answers = answers }) {
                $0.tellApp(id: gone, ["face": "x"])
                $0.askOptions(id: gone)
            }.events
            #expect(events == wanted)
        }
    }

    /// Byte by byte, as research/15 of the notes describes it.
    @Test func writesOptionsAsTheWatchReadsThem() {
        var exchange = AppsExchange()
        exchange.tell("52ec76f9c5c54dbc9dd1e92df551a977", ["a": "xy"])
        guard case .ask(let fields)? = exchange.next(number: 1, now: 0) else { Issue.record("nothing asked"); return }
        let id: [UInt8] = [0x52, 0xEC, 0x76, 0xF9, 0xC5, 0xC5, 0x4D, 0xBC, 0x9D, 0xD1, 0xE9, 0x2D, 0xF5, 0x51, 0xA9, 0x77]
        let values: [UInt8] = [
            0xAB, 0xCD, 0xAB, 0xCD, 0, 0, 0, 9, 0, 2, 0x61, 0, 0, 3, 0x78, 0x79, 0,
            0xDA, 0x7A, 0xDA, 0x7A, 0, 0, 0, 15, 0x0B, 0, 0, 0, 1, 3, 0, 0, 0, 0, 3, 0, 0, 0, 4,
        ]
        var wanted: [UInt8] = [0x22, 62, 0x1A, 60, 0x0A, 16]
        wanted += id
        wanted += [0x12, 40]
        wanted += values
        #expect(fields.bytes == wanted)
    }

    @Test func endsWithTheLink() {
        var keeper = LinkKeeper.test(), watch = PretendGarmin(), now = 0.0
        let tooEarly = keeper.install(Self.app, now: now)
        #expect(!tooEarly, "no watch")
        keeper.radio(isOn: true)
        keeper.start()
        keeper.connected(now: now)
        keeper.channelsOpened(packetSize: 147, now: now)
        func run(until isOver: (inout LinkKeeper) -> Bool) {
            for _ in 0..<20_000 where !isOver(&keeper) {
                while let packet = keeper.nextPacket(now: now) { watch.receive(packet.bytes, now: now) }
                while let packet = watch.nextPacket(now: now) { keeper.receive(Packet(packet), now: now) }
                now += 0.05
            }
        }
        run { $0.phase == .ready }
        let isTaken = keeper.install(Self.app, now: now)
        #expect(isTaken)
        _ = keeper.takeEvents()
        var last: Double?
        run {
            for case .apps(.sending(_, let share)) in $0.takeEvents() { last = share }
            return last.map { $0 > 0.2 } ?? false
        }
        keeper.dropped(now: now)
        let events = keeper.takeEvents()
        #expect(events.contains(.apps(.failed(id: Self.id, .interrupted))))
    }
}

struct AppFileTests {
    @Test func readsIDAndKind() {
        #expect(AppFile(AppsTests.file())?.id == AppsTests.id)
        #expect([0, 1, 2, 3, 5, 9].map { AppFile(AppsTests.file(size: 10, kind: $0))?.kind }
            == [.face, .app, .field, .widget, .audio, .other])
    }

    @Test func refusesEverythingElse() {
        let good = AppsTests.file(size: 100)
        #expect(AppFile([]) == nil && AppFile(Array("<html>not found</html>".utf8)) == nil)
        for length in 0..<good.count { #expect(AppFile(Array(good.prefix(length))) == nil) }
        var dice = Dice(9)
        for _ in 0..<5000 {
            var bad = good
            for _ in 0..<3 { bad[.random(in: 0..<bad.count, using: &dice)] = .random(in: 0...255, using: &dice) }
            _ = AppFile(bad)
        }
    }
}
