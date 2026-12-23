import WatchLink

/// The watch's side of the link in software: for tests, screenshots and the demo mode. It behaves the way the real
/// watch does in our recordings, and like `WatchConnection` it does no input or output and reads no clock.
public struct PretendWatch: Sendable {
    public struct Profile: Equatable, Sendable {
        public var identity: WatchIdentity
        public var features: [UInt8]
        public var batteryPercent: Int

        public init(identity: WatchIdentity, features: [UInt8], batteryPercent: Int) {
            self.identity = identity
            self.features = features
            self.batteryPercent = batteryPercent
        }

        /// An Instinct 3 Solar 45 mm with a made-up unit number.
        public static let instinct3Solar = Profile(
            identity: WatchIdentity(product: 4585, unit: 1_234_567_890, firmware: 1225, protocolVersion: 151,
                                    name: "Instinct 3 - 45mm", model: "45SOL"),
            features: [0xFF, 0xBF, 0xF3, 0xF2, 0x0F, 0x6D, 0xE5, 0xA0, 0xEF, 0xA3, 0x5B, 0x6D, 0xD3, 0x70, 0x20],
            batteryPercent: 86)
    }

    public var profile: Profile

    /// Everything the phone said, in order.
    package private(set) var heard: [Message] = []
    package var time: UInt32?

    private let packetSize: Int
    private let handle: UInt8 = 1
    private var control: [[UInt8]] = []
    private var channel: ReliableChannel?
    private var decoder = FrameDecoder()
    private var exchange = StructuredExchange()

    public init(_ profile: Profile = .instinct3Solar, packetSize: Int = 147) {
        self.profile = profile
        self.packetSize = packetSize
    }

    public var deadline: Double? { channel?.deadline }

    public mutating func nextPacket(now: Double) -> [UInt8]? {
        control.isEmpty ? channel?.nextPacket(now: now) : control.removeFirst()
    }

    public mutating func receive(_ packet: [UInt8], now: Double) {
        if packet.first == 0 { return receiveControl(packet) }
        guard channel?.owns(packet) == true, let data = channel?.receive(packet, now: now) else { return }
        var frames: [[UInt8]] = []
        decoder.feed(data) { frames.append($0) }
        for frame in frames {
            if let message = try? Message(frame: frame) { receive(message) }
        }
    }

    /// Sends any message, as the watch would on its own.
    package mutating func say(_ kind: Message.Kind, _ payload: [UInt8] = []) {
        channel?.send(Framing.encode(Message(kind, payload).frame))
    }

    package mutating func ask(_ fields: Fields) {
        let piece = exchange.begin(fields.bytes)
        say(piece.kind, piece.payload)
    }

    package mutating func closeConversation() {
        control.append([0, 3] + Self.little(LinkControl.client) + [1, 0, handle, 0])
        channel = nil
    }

    // MARK: Channels

    private mutating func receiveControl(_ packet: [UInt8]) {
        guard packet.count >= 13 else { return }
        let client = Array(packet[2..<10])
        switch packet[1] {
        case 5:
            (channel, decoder, exchange) = (nil, FrameDecoder(), StructuredExchange())
            control.append([0, 6] + client + [0, 0, 1])
        case 0:
            control.append([0, 1] + client + packet[10..<12] + [0, 0x80 | handle, 1, 0])
            channel = ReliableChannel(handle: handle, packetSize: packetSize)
            introduce()
        default:
            break
        }
    }

    // MARK: Conversation

    private mutating func introduce() {
        let identity = profile.identity
        var payload: [UInt8] = []
        payload.append(little: identity.protocolVersion)
        payload.append(little: identity.product)
        payload.append(little: identity.unit)
        payload.append(little: identity.firmware)
        payload.append(little: UInt16(4000))
        payload.append(text: identity.name)
        payload.append(text: "Instinct")
        payload.append(text: identity.model)
        payload += [0, 0]
        say(.deviceInformation, payload)
    }

    private mutating func receive(_ message: Message) {
        heard.append(message)
        switch message.kind {
        case .answer:
            receiveAnswer(ByteReader(message.payload))
        case .fileTypes:
            answer(message.kind, [0])
        case .structuredRequest:
            receiveStructured(message)
        case .systemEvent:
            answer(message.kind, [0])
            // The watch reads the clock when it is told that the time may have changed.
            if message.payload.first == SystemEvent.timeUpdated.rawValue { say(.currentTime, Self.little(UInt32(7))) }
        default:
            answer(message.kind)
        }
    }

    private mutating func receiveAnswer(_ reader: ByteReader) {
        var reader = reader
        guard let kind = try? reader.read(UInt16.self), (try? reader.read(UInt8.self)) == 0 else { return }
        switch Message.Kind(rawValue: kind) {
        case .deviceInformation where reader.remaining > 0:
            say(.configuration, [UInt8(profile.features.count)] + profile.features)
        case .currentTime:
            _ = try? reader.read(UInt32.self)
            time = try? reader.read(UInt32.self)
        default:
            break
        }
    }

    private mutating func receiveStructured(_ message: Message) {
        var reader = ByteReader(message.payload)
        guard let piece = try? StructuredExchange.Piece(message.kind, &reader) else { return }
        answer(message.kind, piece.receipt(.kept))
        guard let whole = exchange.collect(piece), Fields(whole[...])?[8]?.has(2) == true else { return }
        let level = Fields().with(1, 1).with(2, UInt64(profile.batteryPercent)).with(3, 0)
        let reply = exchange.begin(Fields().with(8, Fields().with(3, level)).bytes, answering: piece.id)
        say(reply.kind, reply.payload)
    }

    private mutating func answer(_ kind: Message.Kind, _ extra: [UInt8] = []) {
        say(.answer, Self.little(kind.rawValue) + [0] + extra)
    }

    private static func little(_ value: some FixedWidthInteger) -> [UInt8] {
        var out: [UInt8] = []
        out.append(little: value)
        return out
    }
}
