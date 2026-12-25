/// An app, a face, a data field or an activity on the watch, as the watch lists it.
public struct WatchApp: Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case app, widget, face, field, audio, other
    }

    /// The maker's: the same in the app's file and on every watch.
    public var id: String
    public var kind: Kind
    public var name: String
    /// The store's number for it. Nil for an app that did not come from the store: the watch does not know then.
    public var version: Int?
    public var bytes: Int
    /// Came with the watch and cannot be removed.
    public var isBuiltIn: Bool

    public init(id: String, kind: Kind, name: String, version: Int? = nil, bytes: Int, isBuiltIn: Bool = false) {
        self.id = id
        self.kind = kind
        self.name = name
        self.version = version
        self.bytes = bytes
        self.isBuiltIn = isBuiltIn
    }
}

public struct WatchApps: Equatable, Sendable {
    public var apps: [WatchApp]
    public var freeBytes: Int
    /// How many more apps it takes.
    public var freePlaces: Int

    public init(apps: [WatchApp], freeBytes: Int, freePlaces: Int) {
        self.apps = apps
        self.freeBytes = freeBytes
        self.freePlaces = freePlaces
    }
}

/// How an app on the watch can be told that there is something for it.
public enum WakeWay: String, CaseIterable, Sendable {
    /// In the conversation.
    case message
    /// On the channel the watch has for its apps.
    case channel
}

/// An app's file for the watch.
public struct AppPackage: Equatable, Sendable {
    public var id: String
    public var bytes: [UInt8]

    public init(id: String, bytes: [UInt8]) {
        self.id = id
        self.bytes = bytes
    }
}

public enum InstallFailure: String, Error, Codable, Sendable {
    /// Not enough room for its bytes.
    case noRoom
    /// The watch holds as many apps as it can.
    case noPlace
    /// The watch does not take this file.
    case refused
    /// The link was lost or the watch went silent. Worth another try.
    case interrupted
    /// It took the file, and still does not list the app.
    case missing
    case cancelled
}

public enum AppsEvent: Equatable, Sendable {
    case list(WatchApps)
    /// The share that arrived, 0 to 1. It never falls.
    case sending(id: String, Double)
    /// The watch lists the app.
    case installed(id: String)
    case failed(id: String, InstallFailure)
    case removed(id: String)
    case notRemoved(id: String)
    /// It runs on the watch now, or ran already.
    case opened(id: String)
    case notOpened(id: String)
    /// Whether the watch keeps what the app there was told, and what it said to that, in its own number.
    case told(id: String, Bool, code: Int?)
    /// Whether the watch took the news for an app (`WatchConversation.wakeApp`). It may still not have reached it.
    case woken(id: String, WakeWay, Bool)
    /// The texts among the options of an app on the watch.
    case options(id: String, [String: String])
}
