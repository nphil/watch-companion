/// What one write to the watch holds, or one notification from it.
public struct Packet: Equatable, Sendable {
    /// Which of the watch's channels, counted as the app's `WatchKind` lists them.
    public var channel: Int
    public var bytes: [UInt8]

    public init(channel: Int = 0, _ bytes: [UInt8]) {
        self.channel = channel
        self.bytes = bytes
    }
}

public struct LinkOptions: Equatable, Sendable {
    /// True right after pairing: the watch leaves its setup screen.
    public var isFirstPairing = false
    /// What to say when the watch asks to receive notifications through the app instead of through iOS.
    public var sendsNotifications = false
    /// Report every message as a `WatchEvent.trace`.
    public var isTracing = false

    public init() {}
}

/// One conversation with a connected watch, from the first packet to the last. Each brand of watch has its own.
///
/// It does no input or output and reads no clock for its timing: hand it every packet from the watch, send every
/// packet it returns, and call it again at `deadline`. That makes each run repeatable in tests, whatever goes wrong
/// on the way. Times are seconds on any clock that never goes back.
public protocol WatchConversation: Sendable {
    /// Start once the watch's packets reach us. `packetSize` is the most bytes one write can hold.
    mutating func open(packetSize: Int, now: Double)
    mutating func receive(_ packet: Packet, now: Double)
    /// Call until nil whenever the radio has room, after every `receive` and request, and at `deadline`.
    mutating func nextPacket(now: Double) -> Packet?
    /// `nextPacket` would return one now.
    func hasPacket(now: Double) -> Bool
    var deadline: Double? { get }
    mutating func takeEvents() -> [WatchEvent]

    mutating func askBattery()
    /// Makes the watch ring or vibrate for at most `seconds`. Only after `ready`; `WatchEvent.find` says what
    /// the watch answered.
    mutating func findWatch(seconds: Int)
    mutating func stopFinding()
    /// Fetches the wanted pieces, one after the other. Marking them as synced hides them from the maker's own app.
    /// Does nothing before `ready` or while a sync is running.
    mutating func startSync(marksSynced: Bool, wish: @escaping @Sendable (WatchPiece) -> PieceWish, now: Double)
    var isSyncing: Bool { get }
    /// Answers `SyncEvent.received`: the piece is safely on disk, or could not be kept.
    mutating func stored(_ isSafe: Bool, now: Double)

    /// Asks the watch to describe itself: its apps, settings and the like, as raw answers for a report. Nothing on
    /// the watch changes. Reports `WatchEvent.interview`. Does nothing before `ready` or while one is under way.
    mutating func interview(now: Double)
    var isInterviewing: Bool { get }

    /// What to hand the next conversation after a lost link, so that it goes on where this one stopped.
    var leftover: (any Sendable)? { get }
}

extension WatchConversation {
    /// A brand without an interview does nothing.
    public mutating func interview(now: Double) {}
    public var isInterviewing: Bool { false }
}

/// Makes the next conversation; `leftover` is what the one before wanted remembered.
public typealias ConversationFactory =
    @Sendable (_ phone: Phone, _ options: LinkOptions, _ leftover: (any Sendable)?) -> any WatchConversation
