import Foundation
import PretendGarmin
import Testing
import WatchLink
@testable import GarminLink

struct NoticeTests {
    private static let noon = Calendar(identifier: .gregorian)
        .date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 12)) ?? .distantPast

    private static func notice(_ id: UInt32 = 1, _ kind: WatchNotice.Kind = .other, title: String = "Test",
                               text: String = "From Trail") -> WatchNotice {
        WatchNotice(id: id, kind: kind, source: "trail", sourceName: "Trail", title: title, text: text, time: noon)
    }

    private func meet(offers: Bool = true, _ wire: Wire = Wire(), watch: PretendGarmin = PretendGarmin(),
                      then more: (inout GarminConversation, inout PretendGarmin) -> Void)
        -> (events: [NoticeEvent], watch: PretendGarmin) {
        var options = LinkOptions(), wire = wire, watch = watch
        options.offersNotices = offers
        var phone = GarminConversation(phone: .test, options: options)
        phone.open(packetSize: 147, now: 0)
        var events = wire.run(&phone, &watch, seconds: 300)
        more(&phone, &watch)
        events += wire.run(&phone, &watch, seconds: 300)
        return (events.compactMap { if case .notice(let event) = $0 { event } else { nil } }, watch)
    }

    @Test func tellsTheWatchThatItHasNotices() {
        #expect(meet { _, _ in }.events == [.wanted(false), .wanted(true)])
        var off = PretendGarmin()
        off.notices.isOn = false
        #expect(meet(watch: off) { _, _ in }.events == [.wanted(false)], "its wearer's switch is off")
        #expect(meet(offers: false) { _, _ in }.events.isEmpty, "the watch does not even ask")
    }

    @Test func showsANotice() throws {
        let (events, watch) = meet { phone, _ in phone.showNotice(Self.notice()) }
        #expect(events.suffix(2) == [.asked(id: 1), .taken(id: 1)])
        let shown = try #require(watch.notices.shown[1])
        #expect(shown.category == 0)
        #expect(shown.texts[1] == Array("Test".utf8))
        #expect(shown.texts[2] == [])
        #expect(shown.texts[3] == Array("From Trail".utf8))
        #expect(shown.texts[4] == Array("10".utf8))
        #expect(shown.texts[5] == Array("20260101T120000".utf8))
        #expect(shown.texts[127] == [1, 98, 4, 7] + Array("Dismiss".utf8))
        #expect(shown.sourceName == "Trail")
    }

    @Test func sortsTextsApart() {
        let (_, watch) = meet { phone, _ in phone.showNotice(Self.notice(7, .text)) }
        #expect(watch.notices.shown[7]?.category == 12)
    }

    /// Byte by byte, with checksums that were worked out apart from this code.
    @Test func speaksTheKnownBytes() throws {
        var exchange = NoticeExchange()
        #expect(Message(.noticeHeadline, exchange.show(Self.notice())).frame
            == [0x0F, 0, 0xA9, 0x13, 0, 0x12, 0, 1, 1, 0, 0, 0, 2, 0xF4, 0x0E])
        var question = ByteReader([0, 1, 0, 0, 0, 0, 1, 0x40, 0, 2, 0x40, 0, 4, 3, 0, 2, 5, 0x7F, 0, 1, 0])
        let reply = try exchange.asked(&question, now: 0)
        #expect(reply.outline == "texts of 1: 0 1(64) 2(64) 4 3(512) 5 127(256)")
        #expect(reply.receipt == [0, 0])
        var expected: [UInt8] = [0x49, 0, 0x02, 0x31, 0, 0, 0, 1, 0, 0, 0]
        let texts: [(UInt8, [UInt8])] = [
            (0, Array("trail".utf8)), (1, Array("Test".utf8)), (2, []), (3, Array("From Trail".utf8)),
            (5, Array("20260101T120000".utf8)), (127, [1, 98, 4, 7] + Array("Dismiss".utf8)), (4, Array("10".utf8)),
        ]
        for (number, text) in texts { expected += [number, UInt8(text.count), 0] + text }
        #expect(reply.piece == expected, "the size comes last, wherever the watch asks for it")
        #expect(exchange.confirmed(true, now: 0) == nil)
        var source = ByteReader([1] + Array("trail".utf8) + [0, 0])
        var named: [UInt8] = [0x0F, 0, 0x63, 0x4E, 0, 0, 1]
        named += Array("trail".utf8) + [0, 0, 5, 0] + Array("Trail".utf8)
        #expect(try exchange.asked(&source, now: 0).piece == named)
    }

    @Test(arguments: 1...20)
    func bringsALongTextOverABadLink(seed: UInt64) {
        let text = String(repeating: "Grüße 🏔️ ", count: 90)
        var watch = PretendGarmin()
        watch.notices.limit = 1000
        let (events, after) = meet(Wire(lost: 0.1, doubled: 0.2, seed: seed), watch: watch) { phone, _ in
            phone.showNotice(Self.notice(text: text))
        }
        #expect(events.suffix(2) == [.asked(id: 1), .taken(id: 1)])
        let got = after.notices.shown[1]?.texts[3] ?? []
        #expect(got.count <= 1000 && got.count > 980)
        #expect(text.utf8.starts(with: got) && String(validating: got, as: UTF8.self) != nil, "cut between characters")
        #expect(after.notices.pieces > 3)
    }

    @Test func startsAgainWhenAPieceIsDamaged() {
        var watch = PretendGarmin()
        watch.notices.damages = 1
        let (events, after) = meet(watch: watch) { phone, _ in phone.showNotice(Self.notice()) }
        #expect(events.suffix(3) == [.asked(id: 1), .asked(id: 1), .taken(id: 1)])
        #expect(after.notices.shown[1]?.texts[1] == Array("Test".utf8))
    }

    @Test func putsOneAwayOnTheWatchAndFromHere() {
        let (events, watch) = meet { phone, watch in
            phone.showNotice(Self.notice(1))
            var wire = Wire()
            _ = wire.run(&phone, &watch, seconds: 5)
            watch.say(.noticeQuestion, [128, 1, 0, 0, 0, 98, 0])
        }
        #expect(events.last == .dismissed(id: 1))
        #expect(watch.notices.shown.isEmpty)

        let hidden = meet { phone, watch in
            phone.showNotice(Self.notice(2))
            var wire = Wire()
            _ = wire.run(&phone, &watch, seconds: 5)
            phone.hideNotice(id: 2)
            phone.hideNotice(id: 3)
        }
        #expect(hidden.watch.notices.shown.isEmpty)
        #expect(hidden.watch.heard.count { $0.kind == .noticeHeadline } == 2, "nothing about one that is not there")
    }

    @Test func answersQuestionsItCannotServe() throws {
        var exchange = NoticeExchange()
        var gone = ByteReader([0, 9, 0, 0, 0, 1, 64, 0])
        #expect(try exchange.asked(&gone, now: 0).piece == nil)
        var unknown = ByteReader([77, 1])
        #expect(try exchange.asked(&unknown, now: 0).receipt == [1, 160])
        _ = exchange.show(Self.notice())
        var strange = ByteReader([0, 1, 0, 0, 0, 1, 64, 0, 99, 1, 2, 3])
        let reply = try exchange.asked(&strange, now: 0)
        #expect(reply.piece?.count == 6 + 5 + 7, "the title, and nothing after the unknown one")
        var cut = ByteReader([0, 1, 0])
        #expect(throws: ByteReader.Truncated.self) { try exchange.asked(&cut, now: 0) }
    }

    @Test func oneTextWaitsForTheOther() throws {
        var exchange = NoticeExchange()
        _ = exchange.show(Self.notice(1))
        _ = exchange.show(Self.notice(2))
        func ask(_ id: UInt8, at now: Double) throws -> [UInt8]? {
            var reader = ByteReader([0, id, 0, 0, 0, 1, 64, 0])
            return try exchange.asked(&reader, now: now).piece
        }
        #expect(try ask(1, at: 0) != nil)
        #expect(try ask(2, at: 1) == nil)
        #expect(exchange.confirmed(true, now: 1) != nil, "the second follows the first")
        #expect(exchange.takeEvents() == [.asked(id: 1), .asked(id: 2), .taken(id: 1)])
        #expect(try ask(1, at: 20) != nil, "the watch never confirmed the second: it does not block the next one")
    }
}
