/// Numbered packets with acknowledgements, so nothing is lost, doubled or out of order.
///
/// Header, two bytes: `1hhhaaaa aassssss`: channel, the next number expected from the other side, this packet's number.
/// A packet without data only acknowledges. Bookkeeping only: the caller passes the time in and moves the packets.
package struct ReliableChannel: Sendable {
    private static let window = 32  // half the numbers, so an old packet is never mistaken for a new one
    private static let packetsPerAck = 5
    private static let ackDelay = 0.02
    private static let firstTimeout = 1.0
    private static let longestTimeout = 20.0
    private static let patience = 4  // repeats without an answer: 31 seconds
    private static let mostRepeats = 30  // with answers, but without getting on

    private let header: UInt8
    private let room: Int

    private var outbox: [ArraySlice<UInt8>] = []  // the first `sent` are on their way, unacknowledged
    private var firstNumber: UInt8 = 0
    private var sent = 0
    private var next = 0  // falls back to 0 to send everything unacknowledged again
    private var resendAt: Double?
    private var timeout = firstTimeout
    private var unanswered = 0
    private var repeats = 0  // since the last progress

    /// How often everything unacknowledged was sent again.
    package private(set) var resends = 0
    /// When the other side last had everything that was sent.
    package private(set) var emptied = 0.0

    private var expected: UInt8 = 0
    private var received = 0
    private var ackAt: Double?

    package init(handle: UInt8, packetSize: Int) {
        header = 0x80 | (handle & 0x07) << 4
        room = max(1, packetSize - 2)
    }

    /// The other side has said nothing at all for half a minute, or it answers but never takes the next packet. Ask
    /// before `nextPacket`, which would try once more.
    package func isDead(now: Double) -> Bool {
        guard let due = resendAt, due <= now else { return false }
        return unanswered >= Self.patience || repeats >= Self.mostRepeats
    }

    /// When `nextPacket` can have something new although nothing was received or queued.
    package var deadline: Double? {
        switch (resendAt, ackAt) {
        case let (resend?, ack?): min(resend, ack)
        case let (resend, ack): resend ?? ack
        }
    }

    /// `nextPacket` would return one now.
    package func hasPacket(now: Double) -> Bool {
        next < min(outbox.count, Self.window) || deadline.map { $0 <= now } == true
    }

    package func owns(_ packet: [UInt8]) -> Bool {
        packet.count >= 2 && packet[0] & 0xF0 == header
    }

    package mutating func send(_ bytes: [UInt8]) {
        for start in stride(from: 0, to: bytes.count, by: room) {
            outbox.append(bytes[start..<min(start + room, bytes.count)])
        }
    }

    /// The packet's data when it is the next in line. A repeat or a gap is answered with where we are.
    package mutating func receive(_ packet: [UInt8], now: Double) -> ArraySlice<UInt8>? {
        // It is there. So something got lost on the way, which is no reason to wait longer and longer.
        (unanswered, timeout) = (0, Self.firstTimeout)
        resendAt = resendAt.map { min($0, now + timeout) }
        acknowledge(upTo: (packet[0] & 0x0F) << 2 | packet[1] >> 6, now: now)
        guard packet.count > 2 else { return nil }
        guard packet[1] & 0x3F == expected else {
            ackAt = now
            return nil
        }
        expected = (expected + 1) & 0x3F
        received += 1
        ackAt = received >= Self.packetsPerAck ? now : ackAt ?? now + Self.ackDelay
        return packet[2...]
    }

    /// Call until nil whenever the radio has room. Data goes first, because it carries the acknowledgement along.
    package mutating func nextPacket(now: Double) -> [UInt8]? {
        if let due = resendAt, due <= now {
            next = 0
            resends += 1
            unanswered += 1
            repeats += 1
            timeout = min(timeout * 2, Self.longestTimeout)
            resendAt = now + timeout
        }
        if next < min(outbox.count, Self.window) {
            let packet = packet(number: (firstNumber + UInt8(next)) & 0x3F, outbox[next])
            next += 1
            sent = max(sent, next)
            resendAt = resendAt ?? now + timeout
            return packet
        }
        if let due = ackAt, due <= now { return packet(number: 0, []) }
        return nil
    }

    private mutating func packet(number: UInt8, _ data: ArraySlice<UInt8>) -> [UInt8] {
        (received, ackAt) = (0, nil)
        var out: [UInt8] = []
        out.reserveCapacity(data.count + 2)
        out.append(header | expected >> 2)
        out.append(expected << 6 | number)
        out += data
        return out
    }

    private mutating func acknowledge(upTo number: UInt8, now: Double) {
        let count = Int((number &- firstNumber) & 0x3F)
        guard count > 0, count <= sent else { return }
        outbox.removeFirst(count)
        firstNumber = number
        sent -= count
        next = max(0, next - count)
        repeats = 0
        resendAt = sent > 0 ? now + timeout : nil
        if outbox.isEmpty { emptied = now }
    }
}
