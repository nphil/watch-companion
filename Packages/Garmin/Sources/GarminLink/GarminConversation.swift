import Foundation
import WatchLink

/// A `WatchConversation` with a Garmin watch, on channel 0. Channel 1 is the watch's own for messages to its apps; without
/// it everything else works.
public struct GarminConversation: WatchConversation {
    private enum Stage { case closed, clearing, registering, greeting, ready }

    private static let introductionTime = 20.0
    /// Seconds the watch may take to confirm a piece of an answer before the journal says why.
    private static let slow = 2.0

    private let phone: Phone
    private let options: LinkOptions
    private let time: @Sendable () -> PhoneTime

    private var stage = Stage.closed
    private var packetSize = 0
    /// The largest message the watch takes.
    private var messageLimit = 0
    private var introductionEnds: Double?
    private var control: [[UInt8]] = []
    private var channel: ReliableChannel?
    private var decoder = FrameDecoder()
    private var exchange = StructuredExchange()
    private var sync: FileSync?
    /// Asked for while an app was on its way: it follows the app.
    private var nextSync: (marksSynced: Bool, wish: @Sendable (WatchPiece) -> PieceWish)?
    private var settings: SettingsExchange
    private var apps = AppsExchange()
    private var files = SendExchange()
    private var notices = NoticeExchange()
    private var messenger = AppMessenger()
    /// The watch's own requests whose content it wants to fetch piece by piece, and the newest such content.
    private var transferring: Set<UInt16> = []
    private var transfer: (number: UInt64, bytes: [UInt8]) = (0, [])
    /// Answers to the watch's web requests: those about to go out, and those it has not confirmed, with the time their last
    /// piece went out and how often the channel had sent things again by then.
    private var begun: [UInt16] = []
    private var unconfirmed: [UInt16: (since: Double, resends: Int)] = [:]
    private var events: [WatchEvent] = []
    /// The abilities the watch listed. No screen needs them yet.
    package private(set) var features: WatchFeatures?

    /// A file that a lost link cut off; give it to the next conversation.
    package var unfinished: FileSync.Partial? {
        get { sync?.unfinished ?? cutOff }
        set { cutOff = newValue }
    }

    private var cutOff: FileSync.Partial?

    /// `resuming` is the `leftover` of the conversation before this one.
    public init(phone: Phone, options: LinkOptions = LinkOptions(), resuming: (any Sendable)? = nil,
                time: @escaping @Sendable () -> PhoneTime = { PhoneTime() }) {
        self.phone = phone
        self.options = options
        self.time = time
        cutOff = resuming as? FileSync.Partial
        settings = SettingsExchange(locale: phone.locale)
    }

    public var leftover: (any Sendable)? { unfinished }

    // MARK: Moving packets

    public mutating func open(packetSize: Int, now: Double) {
        self.packetSize = packetSize
        (stage, channel, decoder, exchange) = (.clearing, nil, FrameDecoder(), StructuredExchange())
        (sync, nextSync, transferring, begun, unconfirmed) = (nil, nil, [], [], [:])
        settings = SettingsExchange(locale: phone.locale)
        apps = AppsExchange()
        notices = NoticeExchange()
        messenger = AppMessenger()
        introductionEnds = now + Self.introductionTime
        control = [LinkControl.closeAll()]
    }

    public mutating func receive(_ packet: Packet, now: Double) {
        guard packet.channel == 0 else { return messenger.receive(packet.bytes, now: now) }
        let packet = packet.bytes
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

    public mutating func nextPacket(now: Double) -> Packet? {
        guard stage != .closed else { return nil }
        if let end = sync?.deadline, end <= now { perform(sync?.expired(now: now) ?? []) }
        settings.expire(now: now)
        apps.expire(now: now)
        files.expire(now: now)
        messenger.expire(now: now)
        if let end = introductionEnds, end <= now {
            fail(.noIntroduction)
        } else if channel?.isDead(now: now) == true {
            if let page = settings.pageAtRisk(now: now) { events.append(.settings(.lost(page: page))) }
            fail(.silent)
        } else if !control.isEmpty {
            return Packet(control.removeFirst())
        } else if stage == .ready, let packet = messenger.next(now: now) {
            return Packet(channel: 1, packet)
        }
        if let next = nextSync, !isCarryingFiles {
            startSync(marksSynced: next.marksSynced, wish: next.wish, now: now)
        }
        // One question about the settings and one about the apps at a time, after a sync. A file on its way goes first,
        // an app before a route or a workout.
        if stage == .ready, sync == nil {
            if !apps.isUploading, !files.isSending, let (job, message) = settings.next() {
                settings.sent(job, as: ask(message), now: now)
            }
            while !files.isSending, let step = apps.next(number: .random(in: 1 ... .max), now: now) {
                switch step {
                case .ask(let message): apps.asked(as: ask(message))
                case .send(let kind, let payload): send(kind, payload)
                case .tell(let event): tell(event)
                }
            }
            while !apps.isInstalling, let step = files.next(number: .random(in: 1 ... .max), now: now) {
                switch step {
                case .send(let kind, let payload): send(kind, payload)
                case .tell(let event): tell(event)
                }
            }
        }
        for id in begun { unconfirmed[id] = (now, channel?.resends ?? 0) }
        begun = []
        return channel?.nextPacket(now: now).map { Packet($0) }
    }

    public func hasPacket(now: Double) -> Bool {
        stage != .closed && (!control.isEmpty || channel?.hasPacket(now: now) == true
            || (stage == .ready && messenger.isDue)
            || (stage == .ready && sync == nil && ((settings.isDue && !apps.isUploading && !files.isSending)
                || (apps.isDue(now: now) && !files.isSending) || (files.isDue && !apps.isInstalling)
                || (nextSync != nil && !isCarryingFiles))))
    }

    public var deadline: Double? {
        [channel?.deadline, introductionEnds, sync?.deadline, settings.deadline, apps.deadline, files.deadline,
         messenger.deadline].compactMap(\.self).min()
    }

    public mutating func takeEvents() -> [WatchEvent] {
        defer { events.removeAll(keepingCapacity: true) }
        return events + settings.takeEvents().map(WatchEvent.settings) + apps.takeEvents().map(WatchEvent.apps)
            + files.takeEvents().map(WatchEvent.file) + notices.takeEvents().map(WatchEvent.notice)
            + messenger.takeResults().map { WatchEvent.apps(.woken(id: $0.id, .channel, $0.isTaken)) }
    }

    // MARK: Settings and calendar

    public mutating func askSettings(_ page: SettingsAddress?, now: Double) {
        if stage == .ready { settings.ask(page) }
    }

    public mutating func refreshSettings(page: Int, now: Double) {
        if stage == .ready { settings.refresh(page) }
    }

    public mutating func changeSetting(page: Int, row: Int, to change: SettingsChange, now: Double) {
        if stage == .ready { settings.change(page: page, row: row, to: change) }
    }

    public func settingsPageAtRisk(now: Double) -> Int? { settings.pageAtRisk(now: now) }

    public mutating func answerCalendar(_ request: CalendarRequest, with events: [CalendarEvent]) {
        guard stage == .ready, let id = UInt16(exactly: request.id) else { return }
        let first = exchange.begin(CalendarMessage.answer(events, to: request).bytes, answering: id)
        send(first.kind, first.payload)
    }

    // MARK: Apps

    public mutating func askApps() { if stage == .ready { apps.list() } }
    public mutating func install(_ app: AppPackage) { if stage == .ready { apps.install(app) } }
    public mutating func cancelInstall(id: String) { apps.cancel(id) }
    public mutating func removeApp(_ app: WatchApp) { if stage == .ready { apps.remove(app) } }
    public mutating func openApp(id: String) { if stage == .ready { apps.open(id) } }
    public mutating func tellApp(id: String, _ options: [String: String]) { if stage == .ready { apps.tell(id, options) } }
    public mutating func askOptions(id: String) { if stage == .ready { apps.readOptions(id) } }
    public mutating func wakeApp(id: String, by way: WakeWay) {
        guard stage == .ready else { return }
        switch way {
        case .message: apps.wake(id)
        case .channel: messenger.send(.number(1), to: id, key: (0..<16).map { _ in .random(in: 0...255) })
        }
    }
    public var installing: [String] { apps.installing }

    // MARK: Routes and workouts

    public mutating func sendFile(_ file: OutgoingFile) { if stage == .ready { files.send(file) } }
    public mutating func cancelFile(id: String) { files.cancel(id) }
    public var sendingFiles: [String] { files.sending }

    // MARK: Notices

    public mutating func showNotice(_ notice: WatchNotice) {
        if stage == .ready { send(.noticeHeadline, notices.show(notice)) }
    }

    public mutating func hideNotice(id: UInt32) {
        if stage == .ready, let headline = notices.hide(id) { send(.noticeHeadline, headline) }
    }

    /// An app, a route or a workout is on its way: a sync waits.
    private var isCarryingFiles: Bool { apps.isInstalling || files.isSending }

    // MARK: Requests

    private mutating func askBattery() {
        ask(Fields().with(8, Fields().with(2, Fields())))
    }

    public mutating func findWatch(seconds: Int) {
        guard stage == .ready else { return }
        ask(Fields().with(12, Fields().with(1, Fields().with(1, UInt64(max(1, seconds))))))
    }

    public mutating func stopFinding() {
        guard stage == .ready else { return }
        ask(Fields().with(12, Fields().with(3, Fields())))
    }

    /// Offers the watch's FIT files and its reports of faults; its other files are of no use to the app.
    public mutating func startSync(marksSynced: Bool, wish: @escaping @Sendable (WatchPiece) -> PieceWish, now: Double) {
        guard stage == .ready, sync == nil else { return }
        guard !isCarryingFiles else { return nextSync = (marksSynced, wish) }
        nextSync = nil
        askBattery()  // the watch does not say when it slowly runs down, and a link holds for days
        sync = FileSync(resuming: cutOff, marksSynced: marksSynced) {
            $0.kind.isData || $0.kind.isFault ? wish($0.piece) : .ignore
        }
        cutOff = nil
        perform(sync?.start(now: now) ?? [])
    }

    public var isSyncing: Bool { sync != nil }

    public mutating func stored(_ isSafe: Bool, now: Double) {
        perform(sync?.stored(isSafe, now: now) ?? [])
    }

    public mutating func answerWeb(_ request: WebRequest, with answer: WebAnswer) {
        guard stage == .ready, let id = UInt16(exactly: request.id) else { return }
        guard request.format == .raw else { return sendLarge(WebMessage.answer(answer, to: request), answering: id) }
        var number: UInt64?
        if transferring.remove(id) != nil, case .content(let bytes, _, _) = answer {
            transfer = (transfer.number + 1, bytes)
            number = transfer.number
        }
        sendLarge(WebMessage.ownAnswer(answer, to: request, transfer: number), answering: id)
    }

    private mutating func sendLarge(_ fields: Fields, answering id: UInt16) {
        let first = exchange.begin(fields.bytes, answering: id, pieceSize: StructuredExchange.largePiece(for: messageLimit))
        send(first.kind, first.payload)
        if options.isTracing { begun.append(id) }
    }

    /// The part of a transfer that the watch asks for (service 7): its number, the place, the most bytes.
    private func part(_ ask: Fields) -> Fields {
        let number = ask.number(1) ?? 0, start = ask.integer(2) ?? 0
        let out = Fields().with(2, number).with(3, UInt64(max(0, start)))
        guard number == transfer.number else { return Fields().with(7, Fields().with(2, out.with(1, 2))) }
        guard (0...transfer.bytes.count).contains(start) else { return Fields().with(7, Fields().with(2, out.with(1, 3))) }
        let end = min(transfer.bytes.count, start + max(0, ask.integer(3) ?? transfer.bytes.count))
        return Fields().with(7, Fields().with(2, out.with(1, 1).with(4, data: Array(transfer.bytes[start..<end]))))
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
        (cutOff, sync, nextSync) = (unfinished, nil, nil)
        (stage, channel, control, introductionEnds) = (.closed, nil, [], nil)
        events += settings.takeEvents().map(WatchEvent.settings) + apps.takeEvents().map(WatchEvent.apps)
        events += apps.installing.map { .apps(.failed(id: $0, .interrupted)) }
        events += files.takeEvents().map(WatchEvent.file)
        events += files.sending.map { .file(.failed(id: $0, .interrupted)) }
        files = SendExchange()
        settings = SettingsExchange(locale: phone.locale)
        apps = AppsExchange()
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

    private mutating func trace(_ direction: String, _ message: Message) {
        let shown = [.fileData, .noticeText].contains(message.kind) || Self.isPrivate(message) ? "\(message.payload.count) bytes"
            : message.payload.prefix(96).map { String(format: "%02x", $0) }.joined()
                + (message.payload.count > 96 ? "… (\(message.payload.count))" : "")
        // Away from the phone go only the kind and the size, of an answer also its first three bytes, which say to what
        // and with what result: everything else can hold a name or a place.
        let live = message.kind == .answer ? message.payload.prefix(3).map { String(format: "%02x", $0) }.joined() + " " : ""
        events.append(.trace("\(direction) \(message.kind) \(shown)",
                             live: "\(direction) \(message.kind) \(live)(\(message.payload.count) bytes)"))
    }

    /// The watch's settings, the owner's calendar and web addresses, which can hold a position, go into the journal by
    /// their size only.
    private static func isPrivate(_ message: Message) -> Bool {
        guard message.kind == .structuredRequest || message.kind == .structuredReply else { return false }
        var reader = ByteReader(message.payload)
        guard let piece = try? StructuredExchange.Piece(message.kind, &reader) else { return false }
        // A later piece does not say what it is part of. Else its first field: service 1, 2, 7 or 42.
        return piece.offset > 0 || [[0x0A], [0x12], [0x3A], [0xD2, 0x02]].contains { piece.bytes.starts(with: $0) }
    }

    private mutating func send(_ kind: Message.Kind, _ payload: [UInt8] = []) {
        let message = Message(kind, payload)
        if options.isTracing { trace(">", message) }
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
        if options.isTracing { trace("<", message) }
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
                features = WatchFeatures(bits: bits)
                greet()
            case .currentTime:
                tellTime(reference: try reader.read())
            case .structuredRequest, .structuredReply:
                try receiveStructured(message.kind, &reader, now: now)
            case .notificationSubscription:
                // First byte: 0 means the app has notices for the watch, 1 that it has none.
                let wish = reader.rest()
                answer(message.kind, .ok, [options.offersNotices ? 0 : 1] + wish)
                notices.heard(isWanted: wish.first == 1)
            case .noticeQuestion:
                let reply = try notices.asked(&reader, now: now)
                answer(message.kind, .ok, reply.receipt)
                if let piece = reply.piece { send(.noticeText, piece) }
                if let headline = reply.headline { send(.noticeHeadline, headline) }
                if options.isTracing {
                    let line = "Notices: the watch asks for " + reply.outline
                    events.append(.trace(line, live: line))
                }
            case .musicCapabilities:
                answer(message.kind, .ok, [0])  // no music commands: the watch controls music through iOS
            case .authNegotiation:
                answer(message.kind, .ok, [0] + reader.rest())
            case .synchronization:
                answer(message.kind)
                events.append(.syncWanted)
            case .findPhone:
                let seconds = try reader.read(UInt8.self)
                answer(message.kind)
                events.append(.ringPhone(seconds: Int(seconds)))
            case .findPhoneCancel:
                answer(message.kind)
                events.append(.stopRingingPhone)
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
        _ = try reader.read(UInt16.self)  // protocol version
        let product = try reader.read(UInt16.self)
        let unit = try reader.read(UInt32.self)
        let firmware = try reader.read(UInt16.self)
        messageLimit = Int(try reader.read(UInt16.self))
        let name = try reader.text()
        _ = try reader.text()
        events.append(.identified(.garmin(product: product, unit: unit, firmware: firmware, name: name,
                                          model: try reader.text())))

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
        var features = Self.ourFeatures
        if options.offersNotices { features[0] |= 1 << 6 }
        answer(.configuration)
        send(.configuration, [UInt8(features.count)] + features)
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

    /// The abilities a phone may claim, as one bit each: everything except live tracking, satellite data and, unless the
    /// app offers some, notices (bit 6): without that bit the watch never asks for them, and has those of iOS. The apps on
    /// the watch depend on some of them: their web requests on bit 10, installing and managing them on bits 12 to 16,
    /// opening one from here on bit 73.
    private static let ourFeatures: [UInt8] = [
        0xBF, 0xFF, 0x3F, 0xEF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x03, 0xFF, 0x01,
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
        let raw = try reader.read(UInt8.self)
        if [.createFile, .upload, .fileData].contains(kind) {
            guard files.isSending else { return try apps.answered(kind, raw, &reader, now: now) }
            return try files.answered(kind, raw, &reader, now: now)
        }
        if kind == .fileFlags { return perform(sync?.answeredMark(now: now) ?? []) }
        if kind == .noticeText {
            let state = reader.remaining > 0 ? try reader.read(UInt8.self) : 0
            if let piece = notices.confirmed(raw == 0 && state == 0, now: now) { send(.noticeText, piece) }
            return
        }
        guard Verdict(rawValue: raw) == .ok else {
            if kind == .download, sync != nil { perform(FileSync.failure) }
            return
        }
        if kind == .download { perform(try sync?.opened(&reader, now: now) ?? []) }
        if kind == .structuredRequest || kind == .structuredReply, reader.remaining > 0 {
            let receipt = try StructuredExchange.Receipt(&reader)
            let more = exchange.nextPiece(of: kind, after: receipt)
            if kind == .structuredReply { confirmed(receipt.id, hasMore: more != nil, now: now) }
            if let more { send(kind, more) }
            if kind == .structuredRequest, !receipt.isKept {
                settings.refused(receipt.id)
                apps.refused(receipt.id, now: now)
            }
        }
    }

    // MARK: Structured messages

    /// The watch has a piece of an answer. When that took long, the journal says whether the piece was slow to get there
    /// or the watch slow to say so.
    private mutating func confirmed(_ id: UInt16, hasMore: Bool, now: Double) {
        guard let channel, let (since, resends) = unconfirmed[id] else { return }
        unconfirmed[id] = hasMore ? (now, channel.resends) : nil
        guard now - since > Self.slow else { return }
        let arrived = channel.emptied > since ? String(format: "there after %.1f s", channel.emptied - since) : "others waiting"
        let line = String(format: "Slow answer: %.1f s, ", now - since) + arrived + ", sent again \(channel.resends - resends)x"
        events.append(.trace(line, live: line))
    }

    /// Returns the number the answer will name.
    @discardableResult
    private mutating func ask(_ fields: Fields) -> UInt16 {
        // Small ones go as every watch takes them; a face in one piece is there in half the time.
        let piece = exchange.begin(fields.bytes, pieceSize: StructuredExchange.largePiece(for: messageLimit))
        send(piece.kind, piece.payload)
        return piece.id
    }

    private mutating func receiveStructured(_ kind: Message.Kind, _ reader: inout ByteReader,
                                            now: Double) throws(ByteReader.Truncated) {
        let piece = try StructuredExchange.Piece(kind, &reader)
        if kind == .structuredReply {
            settings.wait(for: piece.id, now: now)
            apps.wait(for: piece.id, now: now)
        }
        guard let whole = exchange.collect(piece) else {
            return answer(kind, .ok, piece.receipt(.kept))  // more to come
        }
        guard let fields = Fields(whole[...]) else {
            return answer(kind, .ok, piece.receipt(.unreadable))
        }
        guard kind == .structuredRequest else {
            answer(kind, .ok, piece.receipt(.kept))
            if let answer = fields[42], settings.answered(piece.id, answer, bytes: whole) { return }
            if apps.answered(piece.id, fields, now: now) { return }
            return receiveReply(fields)
        }
        if let service = fields[4], apps.heard(options: service) {
            answer(kind, .ok, piece.receipt(.kept))
        } else if let reply = Self.reply(to: fields) {
            answer(kind)
            let first = exchange.begin(reply.bytes, answering: piece.id)
            send(first.kind, first.payload)
        } else if let request = CalendarMessage.request(fields, id: piece.id) {
            answer(kind)
            events.append(.calendar(request))  // the app answers
        } else if let request = WebMessage.request(fields, id: piece.id), let host = request.host,
                  options.webHosts.contains(host) {
            answer(kind)
            events.append(.web(request))  // the app answers
        } else if options.hasInternet, let (request, wantsTransfer) = WebMessage.ownRequest(fields, id: piece.id) {
            answer(kind)
            if wantsTransfer { transferring.insert(piece.id) }
            if options.isTracing {
                let line = WebMessage.outline(request, wantsTransfer: wantsTransfer)  // names and sizes only
                events.append(.trace(line, live: line))
            }
            events.append(.web(request))  // the app answers
        } else if let ask = fields[7]?[1] {
            answer(kind)
            sendLarge(part(ask), answering: piece.id)
        } else {
            answer(kind, .ok, piece.receipt(receiveNotice(fields) ? .kept : .unknown))
        }
    }

    private mutating func receiveReply(_ fields: Fields) {
        if let status = fields[8]?[3], status.number(1) == 1, let percent = status.number(2), percent <= 100 {
            events.append(.battery(Battery(percent: Int(percent))))
        }
        // The answer to starting or stopping the ringing: 100 is fine.
        if let started = fields[12]?[2]?.number(1) { events.append(.find(started == 100 ? .ringing : .failed)) }
        if let stopped = fields[12]?[4]?.number(1) { events.append(.find(stopped == 100 ? .stopped : .failed)) }
    }

    /// News that needs no reply. False for anything we do not know.
    private mutating func receiveNotice(_ fields: Fields) -> Bool {
        if fields[8]?.has(1) == true {  // battery changed, without the new level
            askBattery()
            return true
        }
        if fields[42]?.has(7) == true {
            events.append(.settings(.valuesChanged))
            return true
        }
        return fields[8]?.has(9) == true  // unlocked
            || fields[13]?.has(14) == true  // connection ready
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
