import Testing
@testable import GarminLink

struct ChecksumTests {
    @Test func matchesThePublishedCheckValue() {
        #expect(Checksum.of(Array("123456789".utf8)) == 0xBB3D)
    }

    @Test func continuesOverPieces() {
        let data = (0..<1000).map { UInt8(truncatingIfNeeded: $0 * 7) }
        #expect(Checksum.of(data[400...], continuing: Checksum.of(data[..<400])) == Checksum.of(data))
    }
}

struct FramingTests {
    private func decode(_ bytes: [UInt8], cut: Int = .max) -> [[UInt8]] {
        var decoder = FrameDecoder(), found: [[UInt8]] = []
        for start in stride(from: 0, to: bytes.count, by: min(cut, bytes.count)) {
            decoder.feed(bytes[start..<min(start + min(cut, bytes.count), bytes.count)]) { found.append($0) }
        }
        return found
    }

    @Test func encodesTheTextbookExamples() {
        #expect(Framing.encode([0x11, 0x22, 0x00, 0x33]) == [0, 3, 0x11, 0x22, 2, 0x33, 0])
        #expect(Framing.encode([0x11, 0, 0, 0]) == [0, 2, 0x11, 1, 1, 1, 0])
        let long = (1...254).map { UInt8($0) }
        #expect(Framing.encode(long) == [0, 0xFF] + long + [0])
        #expect(Framing.encode(long + [0xFF]) == [0, 0xFF] + long + [2, 0xFF, 0])
        #expect(Framing.encode([0] + long) == [0, 1, 0xFF] + long + [0])
    }

    /// Lengths around the block limit, with zeros in every position that matters, cut the way packets cut them.
    @Test(arguments: [1, 2, 3, 145, .max])
    func returnsEveryMessageUnchanged(cut: Int) {
        var dice = Dice(7)
        for length in [1, 2, 6, 252, 253, 254, 255, 256, 257, 508, 509, 510, 4000] {
            for zeros in [0, 1, 4, 300] {
                let message = (0..<length).map { _ in
                    UInt8.random(in: 0..<255, using: &dice) < zeros ? 0 : UInt8.random(in: 1...255, using: &dice)
                }
                let frame = Framing.encode(message)
                #expect(!frame.dropFirst().dropLast().contains(0))
                #expect(decode(frame + frame, cut: cut) == [message, message], "length \(length)")
            }
        }
    }

    @Test func carriesOnAfterDamage() {
        let good = Framing.encode([1, 0, 2, 3])
        #expect(decode([9, 9, 9] + good).last == [1, 0, 2, 3])
        #expect(decode(good.dropLast(3) + good).last == [1, 0, 2, 3])
        #expect(decode([0, 200, 1, 2, 0] + good) == [[1, 0, 2, 3]])
    }
}

struct MessageTests {
    @Test func readsTheShortFormOfTheWatch() throws {
        var frame = Message(.configuration, [1, 2, 3]).frame
        frame[2...3] = [0x32, 0x81]  // counter 1, 5000 + 50
        frame.replaceSubrange(7..., with: withUnsafeBytes(of: Checksum.of(frame[..<7]).littleEndian, Array.init))
        #expect(try Message(frame: frame) == Message(.configuration, [1, 2, 3]))
    }

    @Test func refusesDamage() {
        let frame = Message(.fileData, [1, 2, 3]).frame
        #expect(throws: Message.Damage.length) { try Message(frame: Array(frame.dropLast())) }
        #expect(throws: Message.Damage.length) { try Message(frame: [6, 0, 1]) }
        #expect(throws: Message.Damage.length) { try Message(frame: [2, 0, 1, 1, 1, 1]) }
        for i in 2..<frame.count {
            var bad = frame
            bad[i] ^= 0x10
            #expect(throws: Message.Damage.checksum) { try Message(frame: bad) }
        }
    }
}

struct FieldsTests {
    @Test func writesWhatTheWatchUnderstands() {
        let ask = Fields().with(42, Fields().with(8, Fields().with(1, "en_US").with(2, "us")))
        let recorded: [UInt8] = [0xD2, 2, 0x0D, 0x42, 0x0B, 0x0A, 5, 0x65, 0x6E, 0x5F, 0x55, 0x53, 0x12, 2, 0x75, 0x73]
        #expect(ask.bytes == recorded)
        #expect(Fields().with(8, Fields().with(2, Fields())).bytes == [0x42, 2, 0x12, 0])
    }

    @Test func readsNestedFields() {
        let fields = Fields([0x42, 8, 0x1A, 6, 8, 1, 0x10, 0x64, 0x18, 0])
        #expect(fields?[8]?[3]?.number(2) == 100)
        #expect(fields?[8]?.has(4) == false)
        #expect(fields?[9] == nil)
        #expect(Fields().with(1, .max).number(1) == .max)
    }

    @Test(arguments: [[0x42], [0x42, 5, 1], [0x03], [0x00, 1], [0x08], [0x08] + Array(repeating: 0xFF, count: 11)])
    func refusesDamage(bytes: [UInt8]) {
        #expect(Fields(bytes[...]) == nil)
    }
}

struct ReliableChannelTests {
    /// Both directions at once over a bad link: everything arrives once, in order, also after the numbers wrap.
    @Test(arguments: [(0.0, 0.0), (0.05, 0.0), (0.0, 0.3), (0.2, 0.2), (0.4, 0.1)], [1, 2, 3] as [UInt64])
    func losesNothing(faults: (lost: Double, doubled: Double), seed: UInt64) {
        var wire = Wire(lost: faults.lost, doubled: faults.doubled, seed: seed)
        var a = ReliableChannel(handle: 1, packetSize: 23), b = ReliableChannel(handle: 1, packetSize: 23)
        let fromA = (0..<6000).map { UInt8(truncatingIfNeeded: $0 * 31 ^ $0 >> 5) }
        let fromB = (0..<2500).map { UInt8(truncatingIfNeeded: $0 * 17 ^ $0 >> 3) }
        a.send(fromA)
        b.send(fromB)
        var atA: [UInt8] = [], atB: [UInt8] = [], now = 0.0
        while now < 4000 {
            var moved = false
            if let packet = a.nextPacket(now: now) {
                moved = true
                for _ in 0..<wire.arrivals(of: packet) { atB += b.receive(packet, now: now) ?? [] }
            }
            if let packet = b.nextPacket(now: now) {
                moved = true
                for _ in 0..<wire.arrivals(of: packet) { atA += a.receive(packet, now: now) ?? [] }
            }
            if moved { continue }
            guard let next = [a.deadline, b.deadline].compactMap(\.self).min() else { break }
            now = max(next, now)
        }
        #expect(atB == fromA)
        #expect(atA == fromB)
        #expect(a.deadline == nil && b.deadline == nil, "nothing left to do")
    }

    @Test func ignoresAcknowledgementsForPacketsNeverSent() {
        var channel = ReliableChannel(handle: 1, packetSize: 20)
        channel.send([1])
        #expect(channel.receive([0x90 | 40 >> 2, 40 << 6 & 0xFF], now: 0) == nil)
        #expect(channel.nextPacket(now: 0) == [0x90, 0x00, 1])
        #expect(channel.deadline == 1, "still waiting for the real one")
    }

    @Test func givesUpOnSilence() {
        var channel = ReliableChannel(handle: 1, packetSize: 20), sends = 0
        channel.send([1])
        var now = 0.0
        while !channel.isDead(now: now), channel.nextPacket(now: now) != nil {
            sends += 1
            now = channel.deadline ?? now
        }
        #expect(sends == 5)
        #expect(now == 31, "the last one had its time too")
    }

    /// A watch that answers is there. What got lost goes again after a second, not after ever longer pauses.
    @Test func staysWithAWatchThatAnswers() {
        var channel = ReliableChannel(handle: 1, packetSize: 20), now = 0.0
        channel.send([1])
        for _ in 0..<12 {
            #expect(!channel.isDead(now: now) && channel.nextPacket(now: now) == [0x90, 0x00, 1])
            #expect(channel.receive([0x90, 0x00], now: now + 0.1) == nil, "still waiting for the first packet")
            now = channel.deadline ?? now
        }
        #expect(now < 14)
        #expect(channel.receive([0x90, 0x40], now: now) == nil && channel.deadline == nil, "taken at last")
    }

    @Test func givesUpOnAWatchThatNeverTakesThePacket() {
        var channel = ReliableChannel(handle: 1, packetSize: 20), now = 0.0
        channel.send([1])
        while !channel.isDead(now: now), now < 1000 {
            _ = channel.nextPacket(now: now)
            _ = channel.receive([0x90, 0x00], now: now + 0.1)
            now = channel.deadline ?? 1000
        }
        #expect((30...40).contains(now))
    }

    @Test func waitsWithAcknowledgingUntilItIsWorthAPacket() {
        var channel = ReliableChannel(handle: 1, packetSize: 20)
        _ = channel.receive([0x90, 0, 7], now: 0)
        #expect(channel.nextPacket(now: 0) == nil)
        #expect(channel.deadline == 0.02)
        channel.send([5])
        #expect(channel.nextPacket(now: 0.01) == [0x90, 0x40, 5], "data carries it")
        #expect(channel.deadline == 1.01)
    }
}
