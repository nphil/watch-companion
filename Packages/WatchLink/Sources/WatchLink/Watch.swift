/// What the watch says about itself when a conversation starts.
public struct WatchIdentity: Equatable, Sendable {
    public var product: UInt16
    public var unit: UInt32
    /// Hundredths: 1225 is 12.25.
    public var firmware: UInt16
    public var protocolVersion: UInt16
    public var name: String
    public var model: String

    public init(product: UInt16, unit: UInt32, firmware: UInt16, protocolVersion: UInt16, name: String, model: String) {
        self.product = product
        self.unit = unit
        self.firmware = firmware
        self.protocolVersion = protocolVersion
        self.name = name
        self.model = model
    }
}

public struct Battery: Equatable, Sendable {
    public var percent: Int

    public init(percent: Int) {
        self.percent = percent
    }
}

/// The abilities the watch lists, one bit each. Numbers and names: docs/research/08 in the notes repository.
public struct WatchFeatures: Equatable, Sendable {
    package let bits: [UInt8]

    package init(bits: [UInt8]) {
        self.bits = bits
    }

    public func has(_ bit: Int) -> Bool {
        bits.indices.contains(bit / 8) && bits[bit / 8] >> (bit % 8) & 1 == 1
    }

    public var count: Int { bits.reduce(0) { $0 + $1.nonzeroBitCount } }
}

public enum WatchEvent: Equatable, Sendable {
    case identified(WatchIdentity)
    case features(WatchFeatures)
    /// Both sides have introduced themselves; requests work from here on.
    case ready
    case battery(Battery)
    /// The watch asks for its files to be fetched.
    case syncWanted
    case sync(SyncEvent)
    /// The conversation is over. Reconnect to start a new one.
    case failed(LinkFailure)
    /// Every message, both ways, while `isTracing` is on.
    case heard(Message)
    case said(Message)
}

public enum LinkFailure: Error, Equatable, Sendable {
    /// The watch did not finish the introduction in time.
    case noIntroduction
    /// The watch refused to open the conversation.
    case refused(UInt8)
    /// The watch ended the conversation, for example because another app took over.
    case closedByWatch
    /// The watch stopped acknowledging.
    case silent
}
