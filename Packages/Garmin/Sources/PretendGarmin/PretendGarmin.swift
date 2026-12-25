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
    /// It lists only so many health files that are not marked, the oldest, as the real watch does.
    package var mostUnmarked = Int.max
    package var ignoresMarks = false
    /// Whether it rings when asked to, and for how many seconds it is ringing now.
    package var canRing = true
    package private(set) var ringing: Int?
    /// Its settings, and what the phone asked about them: field 42 of each question.
    package var settings = PretendSettings()
    package private(set) var settingsAsked: [Fields] = []
    package var apps = PretendApps()
    /// It restarted after a question and says nothing until the phone starts over.
    package private(set) var hasCrashed = false
    /// The phone's answers to `askCalendar`: field 1 of each.
    package private(set) var calendarAnswers: [Fields] = []
    /// The phone's answers to `fetch`, and in how many pieces the last one came.
    package private(set) var webAnswers: [Fields] = []
    package private(set) var piecesOfReply = 0
    /// The phone's answers to `fetchOwn`, and what the last one brought as a transfer.
    package private(set) var ownAnswers: [Fields] = []
    package private(set) var transferred: [UInt8] = []
    /// The phone's notices, and whether it wants any: its wearer's own switch.
    package var notices = PretendNotices()
    package var messages = PretendMessages()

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

    package mutating func askCalendar(from: UInt64, to: UInt64, title: UInt64 = 40, place: UInt64 = 20,
                                      notes: UInt64 = 60, events: UInt64 = 10) {
        let request = Fields().with(1, from).with(2, to).with(11, title).with(12, place).with(13, notes).with(14, events)
        ask(Fields().with(1, Fields().with(1, request)))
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

    /// An app on it asks for a page as plain text.
    package mutating func fetch(_ address: String, headers: [WatchObject.Entry] = [], limit: UInt64 = 60_000,
                                takesPacked: Bool = false) {
        let request = Fields().with(1, address).with(2, 1).with(3, data: WatchObject.dictionary(headers).bytes)
        ask(Fields().with(2, Fields().with(1, request.with(5, limit).with(7, takesPacked ? 1 : 0).with(8, 2))))
    }

    /// It asks for a page itself, as it does for the weather.
    package mutating func fetchOwn(_ address: String, headers: [(String, String)] = [], asTransfer: Bool = false) {
        var request = Fields().with(1, address).with(3, 1)
        for (name, value) in headers { request = request.with(5, Fields().with(1, name).with(2, value)) }
        ask(Fields().with(2, Fields().with(5, asTransfer ? request.with(6, 1) : request)))
    }

    /// The next piece of a transfer, until it is whole.
    private mutating func askTransfer(_ number: UInt64) {
        ask(Fields().with(7, Fields().with(1, Fields().with(1, number).with(2, UInt64(transferred.count)).with(3, 6000))))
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
            hasCrashed = false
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
        case .configuration:
            answer(message.kind)
            // It asks for notices only when the phone claims to have some.
            if message.payload.count > 1, message.payload[1] & 1 << 6 != 0 { say(.notificationSubscription, [0, 0]) }
        case .noticeHeadline:
            answer(message.kind)
            if let question = notices.receive(headline: message.payload) { say(.noticeQuestion, question) }
        case .noticeText:
            let (verdict, question) = notices.receive(piece: message.payload)
            answer(message.kind, [verdict])
            if let question { say(.noticeQuestion, question) }
        case .structuredRequest, .structuredReply:
            receiveStructured(message)
        case .download:
            open(ByteReader(message.payload))
        case .createFile, .upload, .fileData:
            if let extra = apps.receive(message) { answer(message.kind, extra) }
        case .fileFlags where ignoresMarks:
            break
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
        case .notificationSubscription:
            // The phone has some, and its wearer lets them through.
            guard notices.isOn, reader.rest().elementsEqual([0, 0, 0]) else { return }
            say(.notificationSubscription, [1, 0])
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
        var unmarked = 0
        return files.reduce(into: [0, 0x50, 1] + Array(repeating: 0, count: 13)) { list, entry in
            let file = entry.file
            if file.kind == .monitoring, !file.isSynced { unmarked += 1 }
            if file.kind == .monitoring, unmarked > mostUnmarked { return }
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
        if message.kind == .structuredReply { piecesOfReply = piece.offset == 0 ? 1 : piecesOfReply + 1 }
        guard let whole = exchange.collect(piece), let fields = Fields(whole[...]) else { return }
        if let calendar = fields[1], calendar.has(2) { calendarAnswers.append(calendar) }
        if let asked = fields[42] { receiveSettings(asked, id: piece.id) }
        if let answer = fields[3].flatMap({ apps.answer(to: $0) }) { reply(Fields().with(3, answer), to: piece.id) }
        if let (answer, more) = fields[4].map({ apps.answer(aboutOptions: $0) }) {
            if let answer { reply(Fields().with(4, answer), to: piece.id) }
            if let more { ask(Fields().with(4, more)) }
        }
        if let answer = fields[24].flatMap({ apps.answer(toMessage: $0) }) { reply(Fields().with(24, answer), to: piece.id) }
        if let answer = fields[2]?[2] { webAnswers.append(answer) }
        if let answer = fields[2]?[6] {
            ownAnswers.append(answer)
            if let number = answer[4]?.number(1) {
                transferred = []
                askTransfer(number)
            }
        }
        if let part = fields[7]?[2], part.number(1) == 1, let number = part.number(2), let bytes = part.data(4), !bytes.isEmpty {
            transferred += bytes
            if transferred.count < ownAnswers.last?[4]?.integer(2) ?? 0 { askTransfer(number) }
        }
        if fields[8]?.has(2) == true {
            let level = Fields().with(1, 1).with(2, UInt64(profile.batteryPercent)).with(3, 0)
            reply(Fields().with(8, Fields().with(3, level)), to: piece.id)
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

    private mutating func receiveSettings(_ asked: Fields, id: UInt16) {
        settingsAsked.append(asked)
        let answer: (Int, Fields)?
        if let page = asked[1]?.integer(1) ?? asked[3]?.integer(1) {
            if page & 0xFFFF == 142 || settings.crashesOn.contains(page) { return crash() }
            if settings.silentOn.contains(page) { return }
            if asked.has(1) {
                answer = (2, settings.definition(of: page).map { Fields().with(1, 0).with(2, $0) } ?? Fields().with(1, 2))
            } else {
                answer = (4, settings.values(of: page).map { Fields().with(1, 0).with(2, $0) } ?? Fields().with(1, 1))
            }
        } else if let change = asked[5] {
            answer = settings.change(change).map { (6, $0) }
        } else if let chosen = asked[10] {
            answer = settings.press(chosen).map { (11, $0) }
        } else {
            answer = nil  // the language
        }
        if let (field, fields) = answer { reply(Fields().with(42, Fields().with(field, fields)), to: id) }
    }

    /// The watch restarts: the link goes dead.
    private mutating func crash() {
        (hasCrashed, channel, control) = (true, nil, [])
    }

    /// Its wearer looks for the phone, and finds it.
    package mutating func findPhone(seconds: UInt8) { say(.findPhone, [seconds]) }
    package mutating func stopFindingPhone() { say(.findPhoneCancel) }

    /// It says its settings changed.
    package mutating func sayValuesChanged() {
        ask(Fields().with(42, Fields().with(7, Fields())))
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
