/// Keeps the watch connected: decides when to connect, when to start a conversation, and when to start over.
///
/// The phone may put the app to sleep at any moment, so nothing here waits for a timer before reconnecting: a delay is
/// handed to the system together with the connection request, which outlives the app.
public struct LinkKeeper: Sendable {
    public enum Command: Equatable, Sendable {
        /// Ask the system to connect, now or after some seconds, however long it takes.
        case connect(after: Double)
        /// Connect now, with no wishes at all: the system did not take the last request.
        case connectPlainly
        /// Find the watch's channels and switch their notifications on.
        case openChannels
        case disconnect
    }

    public enum Phase: Equatable, Sendable {
        case idle, radioOff, connecting, opening, introducing, ready
    }

    /// Long enough to confirm a pairing code.
    private static let openingTime = 60.0
    /// A conversation that lasted this long was a good one.
    private static let goodTime = 30.0
    private static let delays = [0, 1, 3, 10, 30, 120, 600.0]

    public private(set) var phase = Phase.idle

    private let phone: Phone
    private let makeConversation: ConversationFactory
    private var options = LinkOptions()
    private var isWanted = false
    private var isRadioOn = false
    private var openingEnds: Double?
    /// When to ask again after a refused request.
    private var plainAt: Double?
    private var readySince: Double?
    /// We asked for the coming loss ourselves.
    private var isRestarting = false
    private var failures = 0
    private var conversation: (any WatchConversation)?
    private var leftover: (any Sendable)?
    private var commands: [Command] = []
    private var events: [WatchEvent] = []

    public init(phone: Phone, conversation: @escaping ConversationFactory) {
        self.phone = phone
        makeConversation = conversation
    }

    // MARK: What the app wants

    /// Connect and stay connected. Again with other options: takes effect with the next conversation.
    public mutating func start(_ options: LinkOptions = .init()) {
        self.options = options
        guard !isWanted else { return }
        isWanted = true
        failures = 0
        connect()
    }

    /// Let go of the watch, for example to lend it to another app.
    public mutating func stop() {
        guard isWanted else { return }
        isWanted = false
        end(as: .idle)
        commands.append(.disconnect)
    }

    /// Drop the link and make a new one at once.
    public mutating func restart() {
        guard isWanted, isRadioOn else { return }
        failures = 0
        isRestarting = conversation != nil
        commands.append(.disconnect)
        if phase == .connecting { connect() }  // nothing to drop, so nothing would report a loss
    }

    public mutating func askBattery() {
        conversation?.askBattery()
    }

    /// False when no watch is there to ring. See `WatchConversation.findWatch`.
    public mutating func findWatch(seconds: Int) -> Bool {
        guard phase == .ready else { return false }
        conversation?.findWatch(seconds: seconds)
        return true
    }

    public mutating func stopFinding() {
        conversation?.stopFinding()
    }

    /// See `WatchConversation.startSync`. A piece cut off by a lost link goes on where it stopped.
    public mutating func startSync(marksSynced: Bool, wish: @escaping @Sendable (WatchPiece) -> PieceWish,
                                   now: Double) {
        conversation?.startSync(marksSynced: marksSynced, wish: wish, now: now)
        collect(now: now)
    }

    public mutating func stored(_ isSafe: Bool, now: Double) {
        conversation?.stored(isSafe, now: now)
        collect(now: now)
    }

    /// False when no watch is there to ask. See `WatchConversation.askSettings`.
    public mutating func askSettings(_ page: SettingsAddress?, now: Double) -> Bool {
        guard phase == .ready else { return false }
        conversation?.askSettings(page, now: now)
        collect(now: now)
        return true
    }

    public mutating func refreshSettings(page: Int, now: Double) {
        conversation?.refreshSettings(page: page, now: now)
        collect(now: now)
    }

    /// False when no watch is there to change.
    public mutating func changeSetting(page: Int, row: Int, to change: SettingsChange, now: Double) -> Bool {
        guard phase == .ready else { return false }
        conversation?.changeSetting(page: page, row: row, to: change, now: now)
        collect(now: now)
        return true
    }

    public mutating func answerCalendar(_ request: CalendarRequest, with calendar: [CalendarEvent], now: Double) {
        conversation?.answerCalendar(request, with: calendar)
        collect(now: now)
    }

    public mutating func answerWeb(_ request: WebRequest, with answer: WebAnswer, now: Double) {
        conversation?.answerWeb(request, with: answer)
        collect(now: now)
    }

    /// False when no watch is there to ask. See `WatchConversation.askApps`.
    public mutating func askApps(now: Double) -> Bool { withWatch(now: now) { $0.askApps() } }

    /// False when no watch is there. A lost link ends it with `InstallFailure.interrupted`: then install again.
    public mutating func install(_ app: AppPackage, now: Double) -> Bool { withWatch(now: now) { $0.install(app) } }

    public mutating func cancelInstall(id: String, now: Double) { _ = withWatch(now: now) { $0.cancelInstall(id: id) } }
    public mutating func removeApp(_ app: WatchApp, now: Double) -> Bool { withWatch(now: now) { $0.removeApp(app) } }
    public mutating func openApp(id: String, now: Double) -> Bool { withWatch(now: now) { $0.openApp(id: id) } }

    /// False when no watch is there. A lost link ends it with `RouteFailure.interrupted`: then send it again.
    public mutating func sendRoute(_ route: RouteFile, now: Double) -> Bool { withWatch(now: now) { $0.sendRoute(route) } }

    public mutating func cancelRoute(id: String, now: Double) { _ = withWatch(now: now) { $0.cancelRoute(id: id) } }

    private mutating func withWatch(now: Double, _ body: (inout any WatchConversation) -> Void) -> Bool {
        guard phase == .ready, var talk = conversation else { return false }
        body(&talk)
        conversation = talk
        collect(now: now)
        return true
    }

    // MARK: What the radio reports

    public mutating func radio(isOn: Bool) {
        guard isOn != isRadioOn || phase == .idle else { return }
        isRadioOn = isOn
        guard isWanted else { return }
        isOn ? connect() : end(as: .radioOff)
    }

    public mutating func connected(now: Double) {
        guard isWanted, conversation == nil else { return }
        (phase, plainAt) = (.opening, nil)
        openingEnds = now + Self.openingTime
        commands.append(.openChannels)
    }

    /// Packets can flow on every channel. `packetSize` is the most bytes one write can hold.
    public mutating func channelsOpened(packetSize: Int, now: Double) {
        guard isWanted, phase == .opening else { return }
        phase = .introducing
        openingEnds = nil
        conversation = makeConversation(phone, options, leftover)
        conversation?.open(packetSize: packetSize, now: now)
    }

    public mutating func channelFailed() {
        if phase == .opening { commands.append(.disconnect) }
    }

    /// The link is gone, or could not be made. `systemReconnects`: iOS is already connecting again by itself.
    /// `isRefused`: iOS did not take the request, so it keeps no pause for us either. The next one waits here.
    public mutating func dropped(systemReconnects: Bool = false, isRefused: Bool = false, now: Double) {
        let wasGood = readySince.map { now - $0 >= Self.goodTime } ?? false
        failures = wasGood ? 0 : failures + 1
        if isRadioOn, !isRestarting, let page = conversation?.settingsPageAtRisk(now: now) {
            events.append(.settings(.lost(page: page)))
        }
        isRestarting = false
        end(as: isRadioOn ? .idle : .radioOff)
        guard isWanted, isRadioOn else { return }
        if isRefused {
            (phase, plainAt) = (.connecting, now + pause)
        } else if systemReconnects, failures < 3 {
            phase = .connecting
        } else {
            if systemReconnects { commands.append(.disconnect) }  // it would hurry; we want the pause
            connect()
        }
    }

    public mutating func receive(_ packet: Packet, now: Double) {
        conversation?.receive(packet, now: now)
        collect(now: now)
    }

    // MARK: What to do next

    /// Something is due but was not sent yet.
    public func hasPacket(now: Double) -> Bool { conversation?.hasPacket(now: now) ?? false }

    /// Call until nil whenever the radio has room, after every report, and at `deadline`.
    public mutating func nextPacket(now: Double) -> Packet? {
        if let end = openingEnds, end <= now {
            openingEnds = nil
            commands.append(.disconnect)
        }
        if let at = plainAt, at <= now {
            plainAt = nil
            commands.append(.connectPlainly)
        }
        defer { collect(now: now) }
        return conversation?.nextPacket(now: now)
    }

    public var deadline: Double? { openingEnds ?? plainAt ?? conversation?.deadline }

    public mutating func takeCommands() -> [Command] {
        defer { commands.removeAll() }
        return commands
    }

    public mutating func takeEvents() -> [WatchEvent] {
        defer { events.removeAll(keepingCapacity: true) }
        return events
    }

    // MARK: Inside

    private mutating func connect() {
        guard isRadioOn else { return phase = .radioOff }
        (phase, plainAt) = (.connecting, nil)
        commands.append(.connect(after: pause))
    }

    private var pause: Double { Self.delays[min(failures, Self.delays.count - 1)] }

    private mutating func end(as phase: Phase) {
        self.phase = phase
        if let conversation {
            leftover = conversation.leftover
            if conversation.isSyncing { events.append(.sync(.failed)) }
            events += conversation.installing.map { .apps(.failed(id: $0, .interrupted)) }
            events += conversation.sendingRoutes.map { .route(.failed(id: $0, .interrupted)) }
        }
        (conversation, openingEnds, plainAt, readySince) = (nil, nil, nil, nil)
    }

    private mutating func collect(now: Double) {
        for event in conversation?.takeEvents() ?? [] {
            events.append(event)
            switch event {
            case .ready:
                phase = .ready
                readySince = now
            case .failed:
                commands.append(.disconnect)
            default:
                break
            }
        }
    }
}
