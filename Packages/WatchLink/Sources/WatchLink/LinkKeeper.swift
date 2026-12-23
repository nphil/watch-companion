/// Keeps the watch connected: decides when to connect, when to start a conversation, and when to start over.
///
/// The phone may put the app to sleep at any moment, so nothing here waits for a timer before reconnecting: a delay is
/// handed to the system together with the connection request, which outlives the app.
public struct LinkKeeper: Sendable {
    public enum Command: Equatable, Sendable {
        /// Ask the system to connect, now or after some seconds, however long it takes.
        case connect(after: Double)
        /// Find the watch's packet channel and switch its notifications on.
        case openChannel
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
    private let time: @Sendable () -> PhoneTime
    private var options = WatchConnection.Options()
    private var isWanted = false
    private var isRadioOn = false
    private var openingEnds: Double?
    private var readySince: Double?
    private var failures = 0
    private var conversation: WatchConnection?
    private var unfinished: FileSync.Partial?
    private var commands: [Command] = []
    private var events: [WatchEvent] = []

    public init(phone: Phone, time: @escaping @Sendable () -> PhoneTime = { PhoneTime() }) {
        self.phone = phone
        self.time = time
    }

    // MARK: What the app wants

    /// Connect and stay connected. Again with other options: takes effect with the next conversation.
    public mutating func start(_ options: WatchConnection.Options = .init()) {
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
        commands.append(.disconnect)
        if phase == .connecting { connect() }  // nothing to drop, so nothing would report a loss
    }

    public mutating func askBattery() {
        conversation?.askBattery()
    }

    /// See `WatchConnection.startSync`. A file cut off by a lost link goes on where it stopped.
    public mutating func startSync(marksSynced: Bool, wish: @escaping @Sendable (WatchFile) -> FileWish, now: Double) {
        conversation?.startSync(marksSynced: marksSynced, wish: wish, now: now)
        collect(now: now)
    }

    public mutating func stored(_ isSafe: Bool, now: Double) {
        conversation?.stored(isSafe, now: now)
        collect(now: now)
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
        phase = .opening
        openingEnds = now + Self.openingTime
        commands.append(.openChannel)
    }

    /// Packets can flow. `packetSize` is the most bytes one write can hold.
    public mutating func channelOpened(packetSize: Int, now: Double) {
        guard isWanted, phase == .opening else { return }
        phase = .introducing
        openingEnds = nil
        conversation = WatchConnection(phone: phone, options: options, time: time)
        conversation?.unfinished = unfinished
        conversation?.open(packetSize: packetSize, now: now)
    }

    public mutating func channelFailed() {
        if phase == .opening { commands.append(.disconnect) }
    }

    /// The link is gone, or could not be made. `systemReconnects`: iOS is already connecting again by itself.
    public mutating func dropped(systemReconnects: Bool = false, now: Double) {
        let wasGood = readySince.map { now - $0 >= Self.goodTime } ?? false
        failures = wasGood ? 0 : failures + 1
        end(as: isRadioOn ? .idle : .radioOff)
        guard isWanted, isRadioOn else { return }
        if systemReconnects, failures < 3 {
            phase = .connecting
        } else {
            if systemReconnects { commands.append(.disconnect) }  // it would hurry; we want the pause
            connect()
        }
    }

    public mutating func receive(_ packet: [UInt8], now: Double) {
        conversation?.receive(packet, now: now)
        collect(now: now)
    }

    // MARK: What to do next

    /// Something is due but was not sent yet.
    public func hasPacket(now: Double) -> Bool { conversation?.hasPacket(now: now) ?? false }

    /// Call until nil whenever the radio has room, after every report, and at `deadline`.
    public mutating func nextPacket(now: Double) -> [UInt8]? {
        if let end = openingEnds, end <= now {
            openingEnds = nil
            commands.append(.disconnect)
        }
        defer { collect(now: now) }
        return conversation?.nextPacket(now: now)
    }

    public var deadline: Double? { openingEnds ?? conversation?.deadline }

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
        phase = .connecting
        commands.append(.connect(after: Self.delays[min(failures, Self.delays.count - 1)]))
    }

    private mutating func end(as phase: Phase) {
        self.phase = phase
        if let conversation {
            unfinished = conversation.unfinished
            if conversation.isSyncing { events.append(.sync(.failed)) }
        }
        (conversation, openingEnds, readySince) = (nil, nil, nil)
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
