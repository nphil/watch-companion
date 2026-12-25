import Foundation
import PretendGarmin
import Testing
import WatchLink
@testable import GarminLink

struct MessengerTests {
    private static let trio = String(repeating: "03", count: 16)
    private static let gone = String(repeating: "09", count: 16)

    private static func bytes(_ hex: String) -> [UInt8] {
        stride(from: 0, to: hex.count, by: 2).compactMap { UInt8(hex.dropFirst($0).prefix(2), radix: 16) }
    }

    /// The published test values of the cipher.
    @Test(arguments: [
        ("00000000000000000000000000000000", "0000000000000000", "ab043705808c5d57"),
        ("0102040810204080fffefcf8f0e0c080", "0000000000000000", "d1e78be2c746728a"),
        ("9e3779b99b9773e9b979379e6b695156", "ffffffffffffffff", "67ed0ea8e8973fc5"),
        ("0102040810204080fffefcf8f0e0c080", "fffefcf8f0e0c080", "8c3707c01c7fccc4"),
    ])
    func scramblesAsPublished(key: String, plain: String, scrambled: String) {
        #expect(Scrambler.scramble(Self.bytes(plain), with: Self.bytes(key)) == Self.bytes(scrambled))
        #expect(Scrambler.unscramble(Self.bytes(scrambled), with: Self.bytes(key)) == Self.bytes(plain))
    }

    /// Every packet of the shortest message there is, the number 1, worked out apart from this code.
    @Test func sendsTheKnownPackets() {
        var messenger = AppMessenger()
        messenger.send(.number(1), to: Self.trio, key: Array(0..<16))
        var sent: [[UInt8]] = []
        func take() { while let packet = messenger.next(now: 0) { sent.append(packet) } }
        take()
        for answer: [UInt8] in [[0, 1, 0], [0xF1, 2, 5, 0], [0xF1, 2, 0, 0], [0xF1, 2, 2, 0], [0, 2, 0]] {
            messenger.receive(answer, now: 0)
            take()
        }
        let wanted: [String] = [
            "0001" + Self.trio + "00", "f105000102030405060708090a0b0c0d0e0f00", "f1000210000000",
            "0103f37c8d78a851c5a15ead38946eb7db", "f1010161d8", "000201",
        ]
        #expect(sent == wanted.map(Self.bytes))
        #expect(messenger.takeResults().map(\.isTaken) == [true])
        #expect(!messenger.isDue && messenger.deadline == nil)
    }

    private func meet(_ ids: [String], by way: WakeWay, _ watch: PretendGarmin = PretendGarmin())
        -> (events: [AppsEvent], watch: PretendGarmin, seconds: Double) {
        var wire = Wire(), watch = watch, phone = GarminConversation(phone: .test)
        phone.open(packetSize: 147, now: 0)
        _ = wire.run(&phone, &watch, seconds: 60)
        for id in ids { phone.wakeApp(id: id, by: way) }
        var last = 0.0, events: [AppsEvent] = []
        for event in wire.run(&phone, &watch, seconds: 120, react: { _, _, now in last = now }) {
            if case .apps(let event) = event { events.append(event) }
        }
        return (events, watch, last - 60)
    }

    @Test func wakesAnAppOnItsOwnChannel() {
        let (events, watch, _) = meet([Self.trio, Self.trio], by: .channel)
        #expect(events == [.woken(id: Self.trio, .channel, true), .woken(id: Self.trio, .channel, true)])
        #expect(watch.messages.heard.map(\.message) == [.number(1), .number(1)])
        #expect(watch.messages.heard.allSatisfy { $0.app == Array(repeating: 3, count: 16) })
        #expect(!watch.messages.isOpen)
    }

    @Test func saysSoWhenTheWatchTakesNoMessage() {
        var watch = PretendGarmin()
        watch.messages.hasApp = false
        #expect(meet([Self.trio], by: .channel, watch).events == [.woken(id: Self.trio, .channel, false)])
        watch.messages.isSilent = true
        let silent = meet([Self.trio, Self.trio], by: .channel, watch)
        #expect(silent.events == Array(repeating: .woken(id: Self.trio, .channel, false), count: 2))
        #expect(silent.seconds < 20, "it does not wait for long")
        #expect(meet([""], by: .channel).events == [.woken(id: "", .channel, false)], "that is no app")
    }

    @Test func aLongMessageGoesInPieces() {
        var messenger = AppMessenger(), watch = PretendMessages()
        let text = String(repeating: "abc ", count: 55)
        messenger.send(.text(text), to: Self.trio, key: Array(1...16))
        messenger.send(.text(text + text), to: Self.trio, key: Array(1...16))
        while let packet = messenger.next(now: 0) {
            #expect(packet.count <= 20)
            watch.receive(packet)
            while let answer = watch.nextPacket() { messenger.receive(answer, now: 0) }
        }
        #expect(watch.heard.map(\.message) == [.text(text)])
        #expect(messenger.takeResults().map(\.isTaken) == [false, true], "the second is longer than the watch takes")
    }

    @Test func wakesAnAppThroughTheConversation() {
        let (events, watch, _) = meet([Self.trio, Self.gone], by: .message)
        #expect(events == [.woken(id: Self.trio, .message, true), .woken(id: Self.gone, .message, false)])
        #expect(watch.apps.woken == ["03030303-0303-0303-0303-030303030303"])
    }
}
