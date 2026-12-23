import PretendGarmin
import Testing
import WatchLink
@testable import GarminLink

struct WebTests {
    private static let address = "https://maps.invalid/1/tiles?t=16.17549.25885"

    /// An app on the watch asks for `address`; `answer` is what our app says to it.
    private func fetch(_ address: String = address, hosts: Set<String> = ["maps.invalid"], limit: UInt64 = 60_000,
                       wire: Wire = Wire(), answer: WebAnswer = .text("map"))
        -> (requests: [WebRequest], events: [WatchEvent], watch: PretendGarmin) {
        var wire = wire, watch = PretendGarmin(), options = LinkOptions()
        (options.webHosts, options.isTracing) = (hosts, true)
        var phone = GarminConversation(phone: .test, options: options)
        phone.open(packetSize: 147, now: 0)
        _ = wire.run(&phone, &watch, seconds: 60)
        watch.fetch(address, headers: [.init(.text("Accept"), .text("text/plain")), .init(.text("Kind"), .number(1))],
                    limit: limit)
        let events = wire.run(&phone, &watch, seconds: 300) { phone, event, _ in
            if case .web(let request) = event { phone.answerWeb(request, with: answer) }
        }
        return (events.compactMap { if case .web(let request) = $0 { request } else { nil } }, events, watch)
    }

    private func text(_ answer: Fields?) -> String? {
        guard let content = answer?.data(3), case .text(let text)? = WatchObject(content) else { return nil }
        return text
    }

    @Test func handsTheRequestOverAndTheAnswerBack() {
        let (requests, _, watch) = fetch()
        #expect(requests.count == 1)
        #expect(requests.first == WebRequest(id: requests.first?.id ?? 0, address: Self.address,
                                             headers: ["Accept": "text/plain", "Kind": "1"], maxBytes: 60_000))
        #expect(watch.webAnswers.count == 1)
        #expect(watch.webAnswers.first?.number(1) == 100 && watch.webAnswers.first?.number(2) == 200)
        #expect(watch.webAnswers.first?.number(6) == 2, "plain text")
        #expect(text(watch.webAnswers.first) == "map")
    }

    /// The whole text arrives, in pieces as large as the watch takes: 375 bytes each would be ten times slower.
    @Test(arguments: 0...20)
    func carriesLongAnswersInLargePieces(seed: UInt64) {
        let long = String(repeating: "abcdefghij", count: 1000)
        let wire = seed == 0 ? Wire() : Wire(lost: 0.1, doubled: 0.2, seed: seed)
        let watch = fetch(wire: wire, answer: .text(long)).watch
        #expect(watch.webAnswers.count == 1)
        #expect(text(watch.webAnswers.first) == long)
        #expect(watch.piecesOfReply == 3)
        #expect(watch.heard.allSatisfy { $0.payload.count + 6 <= 4000 })
    }

    @Test func refusesEverythingElseAsBefore() {
        let ours: Set = ["maps.invalid"]
        let others: [(String, Set<String>)] = [
            (Self.address, []), ("https://api.example.com/weather?lat=1", ours),
            ("https://maps.invalid.example.com/1", ours), ("nonsense", ours),
        ]
        for (address, hosts) in others {
            let (requests, _, watch) = fetch(address, hosts: hosts)
            #expect(requests.isEmpty && watch.webAnswers.isEmpty)
            #expect(watch.heard.last?.payload.suffix(2) == [1, 100], "unknown request")
        }
    }

    @Test func saysWhatWentWrong() {
        #expect(fetch(answer: .status(404)).watch.webAnswers.first?.number(2) == 404)
        #expect(fetch(answer: .unreachable).watch.webAnswers.first?.number(1) == 300)
        let tooLong = fetch(limit: 10, answer: .text("eleven char")).watch.webAnswers.first
        #expect(tooLong?.number(1) == 402 && tooLong?.has(3) == false)
        #expect(text(fetch(limit: 10, answer: .text("ten  chars")).watch.webAnswers.first) == "ten  chars")
        let endless = String(repeating: "x", count: WatchObject.longestText + 1)
        #expect(fetch(limit: 1 << 30, answer: .text(endless)).watch.webAnswers.first?.number(1) == 402)
    }

    /// An address can hold a position.
    @Test func keepsAddressesOutOfTheJournal() {
        let address = Array("17549".utf8).map { String($0, radix: 16) }.joined()
        for hosts: Set<String> in [["maps.invalid"], []] {
            let lines = fetch(hosts: hosts).events.compactMap { if case .trace(let line) = $0 { line } else { nil } }
            #expect(!lines.isEmpty)
            #expect(!lines.contains { $0.contains(address) || $0.contains("17549") })
        }
    }
}

struct WatchObjectTests {
    /// Mark, length, texts; mark, length, values; members after their whole level.
    @Test func hasTheKnownLayout() {
        #expect(WatchObject.dictionary([]).bytes == [0xDA, 0x7A, 0xDA, 0x7A, 0, 0, 0, 5, 11, 0, 0, 0, 0])
        #expect(WatchObject.text("ab").bytes == [0xAB, 0xCD, 0xAB, 0xCD, 0, 0, 0, 5, 0, 3, 0x61, 0x62, 0]
            + [0xDA, 0x7A, 0xDA, 0x7A, 0, 0, 0, 5, 3, 0, 0, 0, 0])
        let nested = WatchObject.dictionary([.init(.text("a"), .list([.number(1)])), .init(.text("a"), .bool(true))])
        #expect(nested.bytes.suffix(27) == [11, 0, 0, 0, 2, 3, 0, 0, 0, 0, 5, 0, 0, 0, 1, 3, 0, 0, 0, 0, 9, 1]
            + [1, 0, 0, 0, 1], "a text used twice is there once")
    }

    @Test func survivesTheRoundTrip() {
        let values: [WatchObject] = [
            .null, .bool(false), .number(-5), .long(1 << 40), .float(1.5), .double(-0.1), .text(""), .text("Ünï"),
            .list([]), .list([.list([.number(1), .text("x")]), .null, .list([.text("x")])]),
            .dictionary([.init(.text("k"), .dictionary([.init(.number(3), .list([.bool(true)]))])), .init(.text("l"), .null)]),
        ]
        for value in values { #expect(WatchObject(value.bytes) == value) }
        #expect(WatchObject(WatchObject.list(values).bytes) == .list(values))
    }

    @Test func neverCrashesOnDamage() {
        var dice = Dice(5)
        let good = WatchObject.dictionary([.init(.text("key"), .list([.number(1), .text("value"), .null]))]).bytes
        for _ in 0..<20_000 {
            var bad = good
            for _ in 0..<Int.random(in: 1...3, using: &dice) {
                bad[Int.random(in: 0..<bad.count, using: &dice)] = .random(in: 0...255, using: &dice)
            }
            _ = WatchObject(Array(bad.prefix(.random(in: 0...bad.count, using: &dice))))
        }
    }
}
