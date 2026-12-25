/// One message of the conversation: `length, kind, payload, checksum`.
public struct Message: Equatable, Sendable {
    public var kind: Kind
    public var payload: [UInt8]

    package init(_ kind: Kind, _ payload: [UInt8] = []) {
        self.kind = kind
        self.payload = payload
    }

    package enum Damage: Error, Equatable { case length, checksum }

    package init(frame: [UInt8]) throws(Damage) {
        guard frame.count >= 6 else { throw .length }
        let length = Int(frame[0]) | Int(frame[1]) << 8
        guard length >= 6, length <= frame.count else { throw .length }
        guard Checksum.of(frame[..<(length - 2)]) == UInt16(frame[length - 2]) | UInt16(frame[length - 1]) << 8 else {
            throw .checksum
        }
        let raw = UInt16(frame[2]) | UInt16(frame[3]) << 8
        // The watch shortens the kind of its own requests: top bit set, a counter, and the distance from 5000.
        kind = Kind(rawValue: raw & 0x8000 == 0 ? raw : 5000 + raw & 0xFF)
        payload = Array(frame[4..<(length - 2)])
    }

    package var frame: [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(payload.count + 6)
        out.append(little: UInt16(payload.count + 6))
        out.append(little: kind.rawValue)
        out += payload
        out.append(little: Checksum.of(out))
        return out
    }

    public struct Kind: RawRepresentable, Hashable, Sendable, CustomStringConvertible {
        public let rawValue: UInt16

        public init(rawValue: UInt16) {
            self.rawValue = rawValue
        }

        public static let answer = Kind(rawValue: 5000)
        public static let download = Kind(rawValue: 5002)
        public static let upload = Kind(rawValue: 5003)
        public static let fileData = Kind(rawValue: 5004)
        public static let createFile = Kind(rawValue: 5005)
        public static let fileFlags = Kind(rawValue: 5008)
        public static let fileAvailable = Kind(rawValue: 5009)
        public static let deviceInformation = Kind(rawValue: 5024)
        public static let deviceSettings = Kind(rawValue: 5026)
        public static let systemEvent = Kind(rawValue: 5030)
        public static let fileTypes = Kind(rawValue: 5031)
        public static let noticeHeadline = Kind(rawValue: 5033)
        public static let noticeQuestion = Kind(rawValue: 5034)
        public static let noticeText = Kind(rawValue: 5035)
        public static let notificationSubscription = Kind(rawValue: 5036)
        public static let synchronization = Kind(rawValue: 5037)
        public static let findPhone = Kind(rawValue: 5039)
        public static let findPhoneCancel = Kind(rawValue: 5040)
        public static let musicCapabilities = Kind(rawValue: 5042)
        public static let structuredRequest = Kind(rawValue: 5043)
        public static let structuredReply = Kind(rawValue: 5044)
        public static let configuration = Kind(rawValue: 5050)
        public static let currentTime = Kind(rawValue: 5052)
        public static let authNegotiation = Kind(rawValue: 5101)

        private static let names: [Kind: String] = [
            .answer: "answer", .download: "download", .upload: "upload", .fileData: "file data",
            .createFile: "create file", .fileFlags: "file flags",
            .fileAvailable: "file available", .deviceInformation: "device information",
            .deviceSettings: "device settings", .systemEvent: "system event", .fileTypes: "file types",
            .noticeHeadline: "notice headline", .noticeQuestion: "notice question", .noticeText: "notice text",
            .notificationSubscription: "notification subscription", .synchronization: "synchronization",
            .musicCapabilities: "music capabilities", .findPhone: "find phone", .findPhoneCancel: "find phone cancel", .structuredRequest: "structured request",
            .structuredReply: "structured reply", .configuration: "configuration", .currentTime: "current time",
            .authNegotiation: "auth negotiation",
        ]

        public var description: String { Self.names[self] ?? "kind \(rawValue)" }
    }
}

/// How a message is acknowledged.
package enum Verdict: UInt8 {
    case ok = 0, refused, unsupported
}

/// What the phone tells the watch happened.
package enum SystemEvent: UInt8 {
    case syncComplete = 0, syncFailed = 1, pairComplete = 4, syncReady = 8, setupComplete = 14, timeUpdated = 16
}
