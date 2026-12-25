import GarminLink

/// The pretend watch's channel for messages to its apps, as far as it is known: it opens a line for an app, takes a key, a
/// size and pieces, and says of each what it thinks.
package struct PretendMessages: Sendable {
    package struct Heard: Equatable, Sendable {
        package var app: [UInt8]
        package var message: WatchObject
    }

    /// It has such an app.
    package var hasApp = true
    package var isSilent = false
    package private(set) var heard: [Heard] = []
    /// A line that was opened has to be closed again.
    package private(set) var isOpen = false

    private var app: [UInt8] = []
    private var key: [UInt8] = []
    private var size = 0
    private var bytes: [UInt8] = []
    private var outbox: [[UInt8]] = []

    package init() {}

    package mutating func nextPacket() -> [UInt8]? { outbox.isEmpty ? nil : outbox.removeFirst() }

    package mutating func receive(_ packet: [UInt8]) {
        guard !isSilent, packet.count > 1 else { return }
        switch (packet[0], packet[1]) {
        case (0, 1) where packet.count == 19:
            (app, isOpen) = (Array(packet[2..<18]), hasApp)
            outbox.append([0, 1, hasApp ? 0 : 1])
        case (0, 2):
            isOpen = false
            outbox.append([0, 2, 0])
        case (0xF1, 5) where isOpen && packet.count == 19:
            key = Array(packet[2..<18])
            outbox.append([0xF1, 2, 5, 0])
        case (0xF1, 0) where isOpen && packet.count == 7:
            (size, bytes) = (Int(packet[3]) | Int(packet[4]) << 8, [])
            outbox.append([0xF1, 2, 0, 0])
        case (0xF1, 1) where isOpen && packet.count == 5:
            let isWhole = bytes.count == size && Checksum.of(bytes) == UInt16(packet[3]) | UInt16(packet[4]) << 8
            outbox.append([0xF1, 2, 2, isWhole ? 0 : 1])
            guard isWhole else { return }
            let plain = Scrambler.unscramble(bytes, with: key)
            if let message = WatchObject(Array(plain.dropFirst().dropLast(Int(plain[0])))) { heard.append(Heard(app: app, message: message)) }
        case (let mark, _) where isOpen && mark & 0x0F == 1 && Int(mark >> 4) * 19 == bytes.count:
            bytes += packet.dropFirst()
        default:
            break
        }
    }
}
