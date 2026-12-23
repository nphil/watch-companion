/// One conversation with the watch, from the first packet to the last.
///
/// It does no input or output and reads no clock: hand it every packet from the watch, send every packet it returns,
/// and call it again at `deadline`. That makes each run repeatable in tests, whatever goes wrong on the way.
/// Times are seconds on any clock that never goes back.
public struct WatchConnection: Sendable {
    public struct Options: Equatable, Sendable {
        /// True right after pairing: the watch leaves its setup screen.
        public var isFirstPairing = false
        /// What to say when the watch asks to receive notifications through the app instead of through iOS.
        public var sendsNotifications = false
        /// Report every message as an event.
        public var isTracing = false

        public init() {}
    }

    private enum Stage { case closed, clearing, registering, greeting, ready }

    private static let introductionTime = 20.0

    private let phone: Phone
    private let options: Options
    private let time: @Sendable () -> PhoneTime

    private var stage = Stage.closed
    private var packetSize = 0
    private var introductionEnds: Double?
    private var control: [[UInt8]] = []
    private var channel: ReliableChannel?
    private var decoder = FrameDecoder()
    private var exchange = StructuredExchange()
    private var sync: FileSync?
    private var events: [WatchEvent] = []

    /// A file that a lost link cut off; give it to the next conversation.
    package var unfinished: FileSync.Partial? {
        get { sync?.unfinished ?? cutOff }
        set { cutOff = newValue }
    }

    private var cutOff: FileSync.Partial?

    public init(phone: Phone, options: Options = Options(), time: @escaping @Sendable () -> PhoneTime = { PhoneTime() }) {
        self.phone = phone
        self.options = options
        self.time = time
    }

    // MARK: Moving packets

    /// Start once the watch's packets reach us. `packetSize` is the most bytes one write can hold.
    public mutating func open(packetSize: Int, now: Double) {
        self.packetSize = packetSize
        (stage, channel, decoder, exchange, sync) = (.clearing, nil, FrameDecoder(), StructuredExchange(), nil)
        introductionEnds = now + Self.introductionTime
        control = [LinkControl.closeAll()]
    }

    public mutating func receive(_ packet: [UInt8], now: Double) {
        guard stage != .closed, let first = packet.first else { return }
        if first == 0 {
            if let reply = LinkControl.reply(packet) { receive(reply) }
        } else if channel?.owns(packet) == true, let data = channel?.receive(packet, now: now) {
            var frames: [[UInt8]] = []
            decoder.feed(data) { frames.append($0) }
            for frame in frames {
                // A frame with a wrong checksum is dropped: the watch sends it again when nobody answers.
                if let message = try? Message(frame: frame) { receive(message, now: now) }
            }
        }
    }

    /// Call until nil whenever the radio has room, after every `receive` and request, and at `deadline`.
    public mutating func nextPacket(now: Double) -> [UInt8]? {
        guard stage != .closed else { return nil }
        if let end = sync?.deadline, end <= now { perform(FileSync.failure) }
        if let end = introductionEnds, end <= now {
            fail(.noIntroduction)
        } else if channel?.isDead == true {
            fail(.silent)
        } else if !control.isEmpty {
            return control.removeFirst()
        }
        return channel?.nextPacket(now: now)
    }

    /// `nextPacket` would return one now.
    public func hasPacket(now: Double) -> Bool {
        stage != .closed && (!control.isEmpty || channel?.hasPacket(now: now) == true)
    }

    public var deadline: Double? {
        [channel?.deadline, introductionEnds, sync?.deadline].compactMap(\.self).min()
    }

    public mutating func takeEvents() -> [WatchEvent] {
        defer { events.removeAll(keepingCapacity: true) }
        return events
    }

    // MARK: Requests

    public mutating func askBattery() {
        ask(Fields().with(8, Fields().with(2, Fields())))
    }

    /// Fetches the wanted files, one after the other. Marking them as synced hides them from Garmin's own app.
    /// Does nothing before `ready` or while a sync is running.
    public mutating func startSync(marksSynced: Bool, wish: @escaping @Sendable (WatchFile) -> FileWish, now: Double) {
        guard stage == .ready, sync == nil else { return }
        sync = FileSync(resuming: cutOff, marksSynced: marksSynced, wish: wish)
        cutOff = nil
        perform(sync?.start(now: now) ?? [])
    }

    public var isSyncing: Bool { sync != nil }

    /// Answers `SyncEvent.received`: the file is safely on disk, or could not be kept.
    public mutating func stored(_ isSafe: Bool, now: Double) {
        perform(sync?.stored(isSafe, now: now) ?? [])
    }

    private mutating func perform(_ steps: [FileSync.Step]) {
        for step in steps {
            switch step {
            case .ask(let request):
                send(.download, request)
            case .acknowledge(let status, let next):
                var extra = [status]
                extra.append(little: UInt32(next))
                answer(.fileData, .ok, extra)
            case .mark(let file):
                var payload: [UInt8] = []
                payload.append(little: file.index)
                send(.fileFlags, payload + [WatchFile.syncedFlag])
            case .report(let event):
                events.append(.sync(event))
            case .done(let isComplete):
                tell(isComplete ? .syncComplete : .syncFailed)
                cutOff = isComplete ? nil : sync?.unfinished
                sync = nil
            }
        }
    }

    // MARK: The conversation

    private mutating func fail(_ failure: LinkFailure) {
        if sync != nil { events.append(.sync(.failed)) }
        (cutOff, sync) = (unfinished, nil)
        (stage, channel, control, introductionEnds) = (.closed, nil, [], nil)
        events.append(.failed(failure))
    }

    private mutating func receive(_ reply: LinkControl.Reply) {
        let conversation = LinkControl.Service.conversation
        switch reply {
        case .closedAll where stage == .clearing:
            stage = .registering
            control.append(LinkControl.register(conversation))
        case .registered(conversation.rawValue, let status, let handle) where stage == .registering:
            guard status == 0 else { return fail(.refused(status)) }
            stage = .greeting
            channel = ReliableChannel(handle: handle, packetSize: packetSize)
        case .closed(conversation.rawValue, _) where channel != nil:
            fail(.closedByWatch)
        default:
            break
        }
    }

    private mutating func send(_ kind: Message.Kind, _ payload: [UInt8] = []) {
        let message = Message(kind, payload)
        if options.isTracing { events.append(.said(message)) }
        channel?.send(Framing.encode(message.frame))
    }

    /// Every message gets an answer; some answers carry more than the verdict.
    private mutating func answer(_ kind: Message.Kind, _ verdict: Verdict = .ok, _ extra: [UInt8] = []) {
        var payload: [UInt8] = []
        payload.append(little: kind.rawValue)
        payload.append(verdict.rawValue)
        send(.answer, payload + extra)
    }

    private mutating func receive(_ message: Message, now: Double) {
        if options.isTracing { events.append(.heard(message)) }
        var reader = ByteReader(message.payload)
        do throws(ByteReader.Truncated) {
            switch message.kind {
            case .answer:
                try receiveAnswer(&reader, now: now)
            case .fileData:
                if sync == nil {
                    answer(message.kind, .ok, [2, 0, 0, 0, 0])  // nobody asked: stop
                } else {
                    perform(try sync?.piece(&reader, now: now) ?? [])
                }
            case .deviceInformation:
                try introduce(&reader)
            case .configuration:
                let bits = Array(try reader.take(Int(try reader.read(UInt8.self))))
                events.append(.features(WatchFeatures(bits: bits)))
                greet()
            case .currentTime:
                tellTime(reference: try reader.read())
            case .structuredRequest, .structuredReply:
                try receiveStructured(message.kind, &reader)
            case .notificationSubscription:
                // First byte: 0 means the app delivers notifications, 1 that it does not.
                answer(message.kind, .ok, [options.sendsNotifications ? 0 : 1] + reader.rest())
            case .musicCapabilities:
                answer(message.kind, .ok, [0])  // no music commands: the watch controls music through iOS
            case .authNegotiation:
                answer(message.kind, .ok, [0] + reader.rest())
            case .synchronization:
                answer(message.kind)
                events.append(.syncWanted)
            case .fileAvailable:
                answer(message.kind)
            default:
                answer(message.kind, .unsupported)
            }
        } catch {
            answer(message.kind, .refused)
        }
    }

    private mutating func introduce(_ reader: inout ByteReader) throws(ByteReader.Truncated) {
        let version = try reader.read(UInt16.self)
        let product = try reader.read(UInt16.self)
        let unit = try reader.read(UInt32.self)
        let firmware = try reader.read(UInt16.self)
        _ = try reader.read(UInt16.self)  // the largest message it takes
        let name = try reader.text()
        _ = try reader.text()
        let identity = WatchIdentity(product: product, unit: unit, firmware: firmware, protocolVersion: version,
                                     name: name, model: try reader.text())
        events.append(.identified(identity))

        var ours: [UInt8] = []
        ours.append(little: UInt16(150))  // protocol version
        ours.append(little: UInt16.max)  // product and unit: a phone has none
        ours.append(little: UInt32.max)
        ours.append(little: UInt16(7791))  // app version the watch is known to accept
        ours.append(little: UInt16.max)  // no limit on message size
        ours.append(text: phone.name)
        ours.append(text: phone.maker)
        ours.append(text: phone.model)
        ours.append(1)
        // The verdict alone, then again with our details: the order the watch is known to accept.
        answer(.deviceInformation)
        answer(.deviceInformation, .ok, ours)
    }

    private mutating func greet() {
        answer(.configuration)
        send(.configuration, [UInt8(Self.ourFeatures.count)] + Self.ourFeatures)
        send(.fileTypes)
        // Setting, length, value: start syncs by itself, ask for weather, no weather alerts.
        send(.deviceSettings, [3, 6, 1, 1, 7, 1, 1, 8, 1, 0])
        tell(.timeUpdated)
        tell(.syncReady)
        if options.isFirstPairing {
            tell(.pairComplete)
            tell(.syncComplete)
            tell(.setupComplete)
        }
        askBattery()
        // The language for the watch's own settings screens.
        let region = phone.locale.split(separator: "_").last.map { $0.lowercased() } ?? "us"
        ask(Fields().with(42, Fields().with(8, Fields().with(1, phone.locale).with(2, region))))
        if stage != .ready {
            (stage, introductionEnds) = (.ready, nil)
            events.append(.ready)
        }
    }

    /// The abilities a phone may claim, as one bit each: everything except live tracking and satellite data.
    private static let ourFeatures: [UInt8] = [
        0xFF, 0xFF, 0x3F, 0xEF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x03, 0xFF, 0x01,
    ]

    private mutating func tell(_ event: SystemEvent) {
        send(.systemEvent, [event.rawValue, 0])
    }

    private mutating func tellTime(reference: UInt32) {
        let time = time()
        var extra: [UInt8] = []
        extra.append(little: reference)
        extra.append(little: time.now)
        extra.append(little: time.offset)
        extra.append(little: time.summerEnds)
        extra.append(little: time.summerStarts)
        answer(.currentTime, .ok, extra)
    }

    private mutating func receiveAnswer(_ reader: inout ByteReader, now: Double) throws(ByteReader.Truncated) {
        let kind = Message.Kind(rawValue: try reader.read())
        guard try reader.read(UInt8.self) == Verdict.ok.rawValue else {
            if kind == .download, sync != nil { perform(FileSync.failure) }
            return
        }
        if kind == .download { perform(try sync?.opened(&reader, now: now) ?? []) }
        if kind == .structuredRequest || kind == .structuredReply, reader.remaining > 0,
           let more = exchange.nextPiece(of: kind, after: try StructuredExchange.Receipt(&reader)) {
            send(kind, more)
        }
    }

    // MARK: Structured messages

    private mutating func ask(_ fields: Fields) {
        let piece = exchange.begin(fields.bytes)
        send(piece.kind, piece.payload)
    }

    private mutating func receiveStructured(_ kind: Message.Kind,
                                            _ reader: inout ByteReader) throws(ByteReader.Truncated) {
        let piece = try StructuredExchange.Piece(kind, &reader)
        guard let whole = exchange.collect(piece) else {
            return answer(kind, .ok, piece.receipt(.kept))  // more to come
        }
        guard let fields = Fields(whole[...]) else {
            return answer(kind, .ok, piece.receipt(.unreadable))
        }
        guard kind == .structuredRequest else {
            answer(kind, .ok, piece.receipt(.kept))
            return receiveReply(fields)
        }
        if let reply = Self.reply(to: fields) {
            answer(kind)
            let first = exchange.begin(reply.bytes, answering: piece.id)
            send(first.kind, first.payload)
        } else {
            answer(kind, .ok, piece.receipt(receiveNotice(fields) ? .kept : .unknown))
        }
    }

    private mutating func receiveReply(_ fields: Fields) {
        if let status = fields[8]?[3], status.number(1) == 1, let percent = status.number(2), percent <= 100 {
            events.append(.battery(Battery(percent: Int(percent))))
        }
    }

    /// News that needs no reply. False for anything we do not know.
    private mutating func receiveNotice(_ fields: Fields) -> Bool {
        if fields[8]?.has(1) == true {  // battery changed, without the new level
            askBattery()
            return true
        }
        return fields[8]?.has(9) == true  // unlocked
            || fields[13]?.has(14) == true  // connection ready
            || fields[42]?.has(7) == true  // settings changed on the watch
    }

    /// Nil when we have no answer; the watch then carries on without.
    private static func reply(to request: Fields) -> Fields? {
        if let core = request[13] {
            // Where is the phone? Not shared: "no position".
            if core.has(3) { return Fields().with(13, Fields().with(4, Fields().with(1, 2))) }
            // Tell me when it moves: accepted, and not available.
            if let wish = core[5], let kind = wish.number(1) {
                let result = Fields().with(1, 0).with(2, 2)
                return Fields().with(13, Fields().with(6, Fields().with(1, kind).with(2, result)))
            }
        }
        // Ready-made replies for text messages: fine as they are.
        if request[16]?.has(4) == true { return Fields().with(16, Fields().with(5, Fields().with(1, 1))) }
        return nil
    }
}
