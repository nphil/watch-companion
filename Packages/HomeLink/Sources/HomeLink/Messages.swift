import Foundation

/// Who the watch is and how it is doing, as the app knows it from the Bluetooth link.
public struct Device: Codable, Equatable, Sendable {
    public struct Battery: Codable, Equatable, Sendable {
        /// When it was read, UTC seconds.
        public var t: Int
        public var percent: Int
        public var charging: Bool?

        public init(t: Int, percent: Int, charging: Bool? = nil) {
            (self.t, self.percent, self.charging) = (t, percent, charging)
        }
    }

    public struct Link: Codable, Equatable, Sendable {
        public var t: Int
        /// `connected` or `disconnected`.
        public var state: String

        public init(t: Int, isConnected: Bool) {
            (self.t, state) = (t, isConnected ? "connected" : "disconnected")
        }
    }

    public var serial: String
    public var name: String?
    /// Who made it, as the watch's brand is written.
    public var maker: String?
    public var model: String?
    public var productID: Int?
    public var firmware: String?
    public var battery: Battery?
    public var link: Link?

    public init(serial: String, name: String? = nil, maker: String? = nil, model: String? = nil, productID: Int? = nil,
                firmware: String? = nil, battery: Battery? = nil, link: Link? = nil) {
        (self.serial, self.name, self.maker, self.model) = (serial, name, maker, model)
        (self.productID, self.firmware, self.battery, self.link) = (productID, firmware, battery, link)
    }

    enum CodingKeys: String, CodingKey {
        case serial, name, maker, model, firmware, battery, link
        case productID = "product_id"
    }
}

/// Something Home Assistant wants the watch to do. Answer each with `HomeLink.finished`.
public struct Command: Codable, Equatable, Sendable {
    public var id: String
    /// `message`, `find_watch` or `sync_now`.
    public var type: String
    public var createdAt: Int
    public var expiresAt: Int
    public var title: String?
    public var body: String?
    public var priority: String?

    enum CodingKeys: String, CodingKey {
        case id, type, title, body, priority
        case createdAt = "created_at"
        case expiresAt = "expires_at"
    }
}

public struct CommandResult: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable { case done, failed, expired }

    public var id: String
    public var status: Status
    public var detail: String?
}

/// One entry of the watch's Home list.
public struct HomeAction: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// `run`, `toggle`, `lock`, `cover` or `button`.
    public var kind: String
    /// A Material Design Icons name.
    public var icon: String?
    public var state: String?
    /// Ask on the watch before running it.
    public var confirm: Bool
}

/// Why Home Assistant did not take a message.
public enum Reason: String, Sendable {
    case badSignature = "bad_signature"
    case clockSkew = "clock_skew"
    case badSchema = "bad_schema"
    case unsupportedVersion = "unsupported_version"
    case tooLarge = "too_large"
    case wrongWatch = "wrong_watch"
    case setupPending = "setup_pending"
    case recorderUnavailable = "recorder_unavailable"
    case restarting
    case storageError = "storage_error"
    case internalError = "internal_error"
    case inProgress = "in_progress"
    case confirmationRequired = "confirmation_required"
    case notAllowed = "not_allowed"
    case badCommand = "bad_command"
    case unknown
}

/// What became of a message. Nothing is dropped unless it is `delivered`.
public enum Outcome: Equatable, Sendable {
    case delivered
    /// Send again later, unchanged.
    case later(Reason)
    /// Sending it again will not help until someone acts: pair again (`badSignature`), update
    /// (`unsupportedVersion`), choose the paired watch (`wrongWatch`); `badSchema` is a fault of this app.
    case refused(Reason)
    /// Not an answer of the integration: unreachable, another server, or a pairing that was removed.
    case noAnswer
}

public struct Verdict: Equatable, Sendable {
    public var outcome: Outcome
    /// New ones only: each is handed out once.
    public var commands: [Command] = []
    /// The Home list changed; fetch it again.
    public var actionsChanged = false
}

/// A value of the home the person marked in LibreWatch, for the watch face.
public struct HomeValue: Codable, Equatable, Sendable, Identifiable {
    /// Stays when the entity is renamed.
    public var id: String
    public var name: String
    /// As a person reads the state in Home Assistant, nil while it is unknown or unavailable.
    public var text: String?

    public init(id: String, name: String, text: String? = nil) { (self.id, self.name, self.text) = (id, name, text) }
}

struct Reply: Decodable {
    var status: String
    var reason: String?
    var detail: String?
    var replyTo: String?
    var commands: [Command]?
    var actionsRev: String?
    var items: [HomeAction]?
    var values: [HomeValue]?
    var result: String?
    var item: HomeAction?

    enum CodingKeys: String, CodingKey {
        case status, reason, detail, commands, items, values, result, item
        case replyTo = "reply_to"
        case actionsRev = "actions_rev"
    }
}

/// A signed message ready to go: POST `body` with `headers` to `url`.
public struct Outgoing: Sendable {
    public var url: URL
    public var headers: [String: String]
    public var body: Data
    /// Whether it goes to the address inside the home network.
    public var isInternal: Bool { ticket.isInternal }
    /// The seconds this try may wait for an answer, nil for the transport's usual.
    public var timeout: Double?
    var ticket: Ticket
}

/// What is needed to judge the answer.
struct Ticket: Sendable {
    /// `question` asks for the action list only to see who answers.
    enum Kind: String { case hello, batch, ping, actions, action, values, question }

    var kind: Kind
    var signature: String
    var isInternal: Bool
    /// The command results that went along.
    var results: [String] = []
    /// For a batch: the last change it covers.
    var through: Int?
    /// For a hello: what it said.
    var hello: String?
}

public struct Answer: Sendable {
    public var status: Int
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String], body: Data) {
        (self.status, self.headers, self.body) = (status, headers, body)
    }

    func header(_ name: String) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}
