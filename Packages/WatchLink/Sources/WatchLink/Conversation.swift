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
    /// Hosts whose web requests come out as `WatchEvent.web`. The watch hears of all others that we do not know them.
    public var webHosts: Set<String> = []
    /// The app passes on what the watch itself wants from the web and the brand lets through, such as the weather.
    public var hasInternet = false
    /// The watch hears that the app has notices for it. `WatchEvent.notice` says whether it wants them.
    public var offersNotices = false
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

    /// Makes the watch ring or vibrate for at most `seconds`. Only after `ready`; `WatchEvent.find` says what
    /// the watch answered.
    mutating func findWatch(seconds: Int)
    mutating func stopFinding()
    /// Fetches the wanted pieces, one after the other. `marksSynced`: the watch hears which of those that pile up are
    /// stored, so that it makes room for new ones. The maker's own app does not get them any more.
    /// Does nothing before `ready` or while a sync is running; an app on its way to the watch goes first.
    /// Every sync reads the battery too.
    mutating func startSync(marksSynced: Bool, wish: @escaping @Sendable (WatchPiece) -> PieceWish, now: Double)
    var isSyncing: Bool { get }
    /// Answers `SyncEvent.received`: the piece is safely on disk, or could not be kept.
    mutating func stored(_ isSafe: Bool, now: Double)

    /// Asks for a page of the watch's own settings, nil for the first one. Only after `ready`; a running sync goes
    /// first. `WatchEvent.settings` answers.
    mutating func askSettings(_ page: SettingsAddress?, now: Double)
    /// Asks for the values of a page asked before.
    mutating func refreshSettings(page: Int, now: Double)
    mutating func changeSetting(page: Int, row: Int, to change: SettingsChange, now: Double)
    /// The page whose question is open, or went unanswered just before `now`: a link lost then may be its doing.
    func settingsPageAtRisk(now: Double) -> Int?
    /// Answers `WatchEvent.calendar`; without events is an answer too.
    mutating func answerCalendar(_ request: CalendarRequest, with events: [CalendarEvent])
    /// Answers `WatchEvent.web`.
    mutating func answerWeb(_ request: WebRequest, with answer: WebAnswer)

    /// The apps on the watch. Only after `ready`, one thing after the other and after a running sync;
    /// `WatchEvent.apps` answers.
    mutating func askApps()
    /// Also puts a newer version in the place of an older one.
    mutating func install(_ app: AppPackage)
    /// Too late once the whole file is on the watch.
    mutating func cancelInstall(id: String)
    mutating func removeApp(_ app: WatchApp)
    /// Starts an app on the watch.
    mutating func openApp(id: String)
    /// Writes the options of an app on the watch. One that runs hears of it at once; what it does not know is lost.
    mutating func tellApp(id: String, _ options: [String: String])
    /// Reads them. No answer when the watch does not have the app.
    mutating func askOptions(id: String)
    /// Tells an app on the watch that there is something for it: one made for that then asks. Only the watch's word that
    /// it took this comes back.
    mutating func wakeApp(id: String, by way: WakeWay)
    /// The apps that are not on the watch yet. The end of the conversation ends them.
    var installing: [String] { get }

    /// Puts a route or a workout on the watch. Only after `ready`, after a running sync and an app on its way;
    /// `WatchEvent.file` answers.
    mutating func sendFile(_ file: OutgoingFile)
    /// Too late once the whole file is on the watch. No event follows.
    mutating func cancelFile(id: String)
    /// The files that are not on the watch yet. The end of the conversation ends them.
    var sendingFiles: [String] { get }

    /// Puts a notice of the app's own on the watch's screen, as a rule with `LinkOptions.offersNotices`. Only after
    /// `ready`; `WatchEvent.notice` says what the watch does with it.
    mutating func showNotice(_ notice: WatchNotice)
    /// Takes it off the watch.
    mutating func hideNotice(id: UInt32)

    /// What to hand the next conversation after a lost link, so that it goes on where this one stopped.
    var leftover: (any Sendable)? { get }
}

/// Makes the next conversation; `leftover` is what the one before wanted remembered.
public typealias ConversationFactory =
    @Sendable (_ phone: Phone, _ options: LinkOptions, _ leftover: (any Sendable)?) -> any WatchConversation
