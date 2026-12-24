/// A route or a workout as the file a watch takes.
public struct OutgoingFile: Equatable, Sendable {
    /// What the watch is to make of it.
    public enum Kind: Equatable, Sendable { case route, workout }

    public var kind: Kind
    public var id: String
    public var bytes: [UInt8]

    public init(_ kind: Kind, id: String, bytes: [UInt8]) {
        (self.kind, self.id, self.bytes) = (kind, id, bytes)
    }
}

public enum SendFailure: Error, Equatable, Sendable {
    /// The step of sending at which something went wrong.
    public enum Step: Sendable { case place, start, piece }

    /// The watch said no. `code` is its status; `isOutright` when it turned the message itself down.
    case refused(Step, code: Int, isOutright: Bool)
    /// The watch is there and does not answer.
    case silent(Step)
    /// The link was lost. Worth another try.
    case interrupted
}

public enum SendEvent: Equatable, Sendable {
    /// The share that arrived, 0 to 1. It never falls.
    case sending(id: String, Double)
    /// The whole file is on the watch.
    case sent(id: String)
    case failed(id: String, SendFailure)
}
