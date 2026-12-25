import Foundation

/// A notice of the app's own for the watch's screen. What iOS itself hands to a paired watch is not among them.
public struct WatchNotice: Equatable, Sendable {
    /// What the watch sorts by: it can let texts through while everything else is off.
    public enum Kind: Sendable {
        case text, other
    }

    /// The app's number for it. One shown again under its number takes the place of the older one.
    public var id: UInt32
    public var kind: Kind
    /// Where it comes from: an identifier for the watch, and the name its wearer reads.
    public var source: String
    public var sourceName: String
    public var title: String
    public var subtitle: String
    public var text: String
    public var time: Date

    public init(id: UInt32, kind: Kind = .other, source: String, sourceName: String, title: String, subtitle: String = "",
                text: String, time: Date) {
        self.id = id
        self.kind = kind
        self.source = source
        self.sourceName = sourceName
        self.title = title
        self.subtitle = subtitle
        self.text = text
        self.time = time
    }
}

public enum NoticeEvent: Equatable, Sendable {
    /// Whether the watch wants the app's notices. It says so after the introduction, if `LinkOptions.offersNotices`.
    case wanted(Bool)
    /// It took the headline and asks for the text.
    case asked(id: UInt32)
    /// It has the whole text.
    case taken(id: UInt32)
    /// Its wearer put it away on the watch.
    case dismissed(id: UInt32)
}
