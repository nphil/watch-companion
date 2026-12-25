import Foundation

/// What the watch says about itself when a conversation starts.
public struct WatchIdentity: Equatable, Sendable {
    public var maker: String
    /// As the watch writes it, not necessarily the name it is sold under.
    public var model: String
    public var name: String
    public var serial: String
    public var firmware: String
    public var productNumber: Int?

    public init(maker: String, model: String, name: String, serial: String, firmware: String,
                productNumber: Int? = nil) {
        self.maker = maker
        self.model = model
        self.name = name
        self.serial = serial
        self.firmware = firmware
        self.productNumber = productNumber
    }
}

public struct Battery: Equatable, Sendable {
    public var percent: Int

    public init(percent: Int) {
        self.percent = percent
    }
}

/// A piece of data the watch offers, for example one of its files.
public struct WatchPiece: Hashable, Sendable {
    /// The same while the piece grows, and safe as a file name.
    public var name: String
    public var size: Int
    public var date: Date?
    /// Some app fetched it before.
    public var isSynced: Bool
    /// No data: the watch's own words on something that went wrong there. Such pieces come first.
    public var isFault: Bool

    public init(name: String, size: Int, date: Date? = nil, isSynced: Bool = false, isFault: Bool = false) {
        self.name = name
        self.size = size
        self.date = date
        self.isSynced = isSynced
        self.isFault = isFault
    }
}

/// What to do with a piece the watch offers.
public enum PieceWish: Sendable {
    case fetch
    /// It is safely stored here already.
    case have
    case ignore
}

public enum SyncEvent: Equatable, Sendable {
    /// What will be fetched.
    case started([WatchPiece])
    case progress(WatchPiece, bytes: Int)
    /// Complete and checked. Nothing more comes until `stored` is called.
    case received(WatchPiece, [UInt8])
    /// The watch would not hand it over; the rest goes on.
    case skipped(WatchPiece)
    /// So many pieces stored in earlier syncs are marked as fetched. `started` follows once more, with what they had hidden.
    case marked(Int)
    case finished
    /// The watch stopped answering. What was received is safe, the next sync does the rest.
    case failed
}

/// The watch's answer to `findWatch` or `stopFinding`.
public enum FindResult: Equatable, Sendable {
    case ringing, stopped, failed
}

public enum WatchEvent: Equatable, Sendable {
    case identified(WatchIdentity)
    /// Both sides have introduced themselves; requests work from here on.
    case ready
    case battery(Battery)
    case find(FindResult)
    /// The watch looks for its phone: ring for this many seconds. Another one while it rings starts the time again.
    case ringPhone(seconds: Int)
    /// The watch has found it, or has given up.
    case stopRingingPhone
    /// The watch asks for its data to be fetched.
    case syncWanted
    case sync(SyncEvent)
    case settings(SettingsEvent)
    case calendar(CalendarRequest)
    case web(WebRequest)
    case apps(AppsEvent)
    case file(SendEvent)
    case notice(NoticeEvent)
    /// The conversation is over. Reconnect to start a new one.
    case failed(LinkFailure)
    /// One line for each message, both ways, while `isTracing` is on. `live` is the same without anything a message
    /// holds, for a log that leaves the phone.
    case trace(String, live: String)
}

public enum LinkFailure: Error, Equatable, Sendable {
    /// The watch did not finish the introduction in time.
    case noIntroduction
    /// The radio took nothing any more, although nobody called the link lost.
    case blocked
    /// The watch refused to open the conversation, with its own code.
    case refused(UInt8)
    /// The watch ended the conversation, for example because another app took over.
    case closedByWatch
    /// The watch stopped acknowledging.
    case silent
}
