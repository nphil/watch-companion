import GarminLink
import WatchLink

/// The watch's side of the link in software: for tests, screenshots and the demo mode. It behaves the way the real
/// watch does in our recordings, and like `GarminConversation` it does no input or output and reads no clock.
public struct PretendGarmin: Sendable {
    public struct Profile: Equatable, Sendable {
        public var product: UInt16
        public var unit: UInt32
        /// Hundredths: 1225 is 12.25.
        public var firmware: UInt16
        public var name: String
        public var model: String
        public var features: [UInt8]
        public var batteryPercent: Int

        /// What the phone learns from it.
        public var identity: WatchIdentity {
            .garmin(product: product, unit: unit, firmware: firmware, name: name, model: model)
        }

        public init(product: UInt16, unit: UInt32, firmware: UInt16, name: String, model: String, features: [UInt8],
                    batteryPercent: Int) {
            (self.product, self.unit, self.firmware) = (product, unit, firmware)
            (self.name, self.model) = (name, model)
            self.features = features
            self.batteryPercent = batteryPercent
        }

        /// An Instinct 3 Solar 45 mm with a made-up unit number.
        public static let instinct3Solar = Profile(
            product: 4585, unit: 1_234_567_890, firmware: 1225, name: "Instinct 3 - 45mm", model: "45SOL",
            features: [0xFF, 0xBF, 0xF3, 0xF2, 0x0F, 0x6D, 0xE5, 0xA0, 0xEF, 0xA3, 0x5B, 0x6D, 0xD3, 0x70, 0x20],
            batteryPercent: 86)
    }

    public struct File: Equatable, Sendable {
        public var file: WatchFile
        public var bytes: [UInt8]

        public init(index: UInt16, kind: WatchFile.Kind, stamp: UInt32, bytes: [UInt8]) {
            file = WatchFile(index: index, kind: kind, number: index - 1, size: bytes.count, stamp: stamp)
            self.bytes = bytes
        }
    }

    public var profile: Profile
    public var files: [File] = []
    /// Older watches start a cut-off file from the beginning.
    package var canResume = true
    /// Files it will not hand over, sends with a wrong checksum, or stops sending halfway.
    package var refuses: Set<UInt16> = []
    package var damages: Set<UInt16> = []
    package var stallsOn: UInt16?
    /// Whether it rings when asked to, and for how many seconds it is ringing now.
    package var canRing = true
    package private(set) var ringing: Int?
    /// Its made-up settings pages: what each page's rows lead to. Page `silentPage` is never answered.
    package var pages: [UInt64: [UInt64]] = [16: [201, 202], 201: [16, 303], 202: [404], 303: []]
    package static let silentPage: UInt64 = 404
    /// Pages above this number are not answered either.
    package var isSilentBeyond = UInt64.max
    /// Every page leads to two more, without end.
    package var isEndless = false

    /// Everything the phone said, in order.
    package private(set) var heard: [Message] = []
    package var time: UInt32?

    private let packetSize: Int
    private let handle: UInt8 = 1
    private var control: [[UInt8]] = []
    private var channel: ReliableChannel?
    private var decoder = FrameDecoder()
    private var exchange = StructuredExchange()
    private var sending: (index: UInt16, bytes: [UInt8], next: Int)?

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
            (channel, decoder, exchange, sending) = (nil, FrameDecoder(), StructuredExchange(), nil)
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
        var payload: [UInt8] = []
        payload.append(little: UInt16(151))  // protocol version
        payload.append(little: profile.product)
        payload.append(little: profile.unit)
        payload.append(little: profile.firmware)
        payload.append(little: UInt16(4000))
        payload.append(text: profile.name)
        payload.append(text: "Instinct")
        payload.append(text: profile.model)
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
        case .download:
            open(ByteReader(message.payload))
        case .fileFlags:
            let index = UInt16(message.payload[0]) | UInt16(message.payload[1]) << 8
            if let i = files.firstIndex(where: { $0.file.index == index }) { files[i].file.isSynced = true }
            answer(message.kind, [0] + Self.little(index - 1) + [message.payload[2]])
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
        case .structuredReply:
            guard let receipt = try? StructuredExchange.Receipt(&reader),
                  let more = exchange.nextPiece(of: .structuredReply, after: receipt) else { return }
            say(.structuredReply, more)
        case .currentTime:
            _ = try? reader.read(UInt32.self)
            time = try? reader.read(UInt32.self)
        case .fileData:
            guard (try? reader.read(UInt8.self)) == 0, let next = try? reader.read(UInt32.self) else { return sending = nil }
            sending?.next = Int(next)
            sendPiece()
        default:
            break
        }
    }

    // MARK: Files

    private static let pieceSize = 3969

    private var list: [UInt8] {
        files.reduce(into: [0, 0x50, 1] + Array(repeating: 0, count: 13)) { list, entry in
            let file = entry.file
            list.append(little: file.index)
            list += [file.kind.type, file.kind.subtype]
            list.append(little: file.number)
            list += [0, 0xA0 | (file.isSynced ? WatchFile.syncedFlag : 0)]
            list.append(little: UInt32(entry.bytes.count))
            list.append(little: file.stamp)
        }
    }

    private mutating func open(_ reader: ByteReader) {
        var reader = reader
        guard let index = try? reader.read(UInt16.self), let offset = try? reader.read(UInt32.self),
              let mode = try? reader.read(UInt8.self) else { return }
        guard let bytes = index == 0 ? list : files.first(where: { $0.file.index == index })?.bytes,
              mode == 1 || canResume, offset <= bytes.count, !refuses.contains(index) else {
            return answer(.download, [1, 0, 0, 0, 0])
        }
        answer(.download, [0] + Self.little(UInt32(bytes.count)))
        sending = (index, bytes, Int(offset))
        sendPiece()
    }

    private mutating func sendPiece() {
        guard let (index, bytes, start) = sending, start < bytes.count else { return sending = nil }
        if index == stallsOn, start > 0 { return }
        let end = min(start + Self.pieceSize, bytes.count)
        let checksum = Checksum.of(bytes[..<end]) ^ (damages.contains(index) && end == bytes.count ? 1 : 0)
        say(.fileData, [0] + Self.little(checksum) + Self.little(UInt32(start)) + bytes[start..<end])
    }

    private mutating func receiveStructured(_ message: Message) {
        var reader = ByteReader(message.payload)
        guard let piece = try? StructuredExchange.Piece(message.kind, &reader) else { return }
        answer(message.kind, piece.receipt(.kept))
        guard let whole = exchange.collect(piece), let fields = Fields(whole[...]) else { return }
        if fields[8]?.has(2) == true {
            let level = Fields().with(1, 1).with(2, UInt64(profile.batteryPercent)).with(3, 0)
            reply(Fields().with(8, Fields().with(3, level)), to: piece.id)
        }
        if fields[3]?.has(1) == true { reply(Fields().with(3, Fields().with(2, apps)), to: piece.id) }
        if let ask = fields[42]?[1] {
            let number = ask.number(1)
            if number != Self.silentPage, number ?? 0 <= isSilentBeyond {
                reply(Fields().with(42, Fields().with(2, page(number))), to: piece.id)
            }
        }
        if let ask = fields[42]?[3] {
            let value = Fields().with(1, 0).with(2, "On")
            reply(Fields().with(42, Fields().with(4, Fields().with(1, ask.number(1) ?? 0).with(2, value))), to: piece.id)
        }
        if let find = fields[12] {
            let status = Fields().with(1, canRing ? 100 : 200)
            if let start = find[1] {
                if canRing { ringing = start.number(1).map { Int($0) } }
                reply(Fields().with(12, Fields().with(2, status)), to: piece.id)
            } else if find.has(3) {
                ringing = nil
                reply(Fields().with(12, Fields().with(4, status)), to: piece.id)
            }
        }
    }

    /// Long enough to travel in pieces.
    private var apps: Fields {
        (1...12).reduce(Fields().with(1, 1_000_000).with(2, 30)) { list, number in
            let app = Fields().with(1, "made-up-id-\(number)").with(2, 1).with(3, "Pretend app \(number)")
            return list.with(3, app)
        }
    }

    /// A page is its number, a title and rows; each row has a number, a type, a title and what a tap does. A page
    /// that is not there is its number and a complaint.
    private func page(_ number: UInt64?) -> Fields {
        guard let number, let links = isEndless ? [number * 2 + 1000, number * 2 + 1001] : pages[number] else {
            return Fields().with(1, number ?? 0).with(9, 1)
        }
        return links.enumerated().reduce(Fields().with(1, number).with(2, "Settings page \(number)")) { page, link in
            let row = Fields().with(1, UInt64(link.offset)).with(2, 2).with(3, "Row title")
            return page.with(3, row.with(4, Fields().with(1, link.element)))
        }.with(3, Fields().with(1, 9).with(2, 1).with(3, "A row that leads nowhere"))
    }

    private mutating func reply(_ fields: Fields, to id: UInt16) {
        let piece = exchange.begin(fields.bytes, answering: id)
        say(piece.kind, piece.payload)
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
