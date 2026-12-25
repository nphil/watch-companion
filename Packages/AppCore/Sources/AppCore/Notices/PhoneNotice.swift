import Foundation

/// A notification of another app on this iPhone, as the person's automation hands it over.
public struct PhoneNotice: Codable, Equatable, Sendable {
    /// The bundle identifier of its app. Empty when iOS did not say.
    public var app: String
    public var appName: String?
    public var title: String
    public var subtitle: String
    public var text: String
    /// Who wrote it, where its app says so.
    public var sender: String?
    /// Its app calls it time sensitive.
    public var isUrgent: Bool
    public var time: Date

    public init(app: String, appName: String? = nil, title: String, subtitle: String = "", text: String, sender: String? = nil,
                isUrgent: Bool = false, time: Date) {
        func clean(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
        self.app = clean(app)
        self.appName = appName.map(clean).flatMap { $0.isEmpty ? nil : $0 }
        self.title = clean(title)
        self.subtitle = clean(subtitle)
        self.text = clean(text)
        self.sender = sender.map(clean).flatMap { $0.isEmpty ? nil : $0 }
        self.isUrgent = isUrgent
        self.time = time
    }

    /// Nothing to show.
    public var isEmpty: Bool { title.isEmpty && subtitle.isEmpty && text.isEmpty }

    /// What to call its app: as iOS names it, or the last part of its identifier.
    public var source: String { appName ?? Self.name(of: app) }

    static func name(of app: String) -> String {
        let parts = app.split(separator: ".").filter { !["app", "ios", "iphone", "mobile", "client"].contains($0.lowercased()) }
        guard let last = parts.last else { return app }
        return last.prefix(1).uppercased() + last.dropFirst()
    }
}

/// What a notification is about.
public enum NoticeKind: String, Codable, CaseIterable, Sendable {
    /// Somebody wrote to or called the person.
    case message
    /// A code to sign in or to confirm something with.
    case code
    /// Something is wrong or needs a look now: the house, the weather, safety, health.
    case alarm
    case delivery
    /// Appointments, reminders, travel.
    case plan
    /// Something was paid, booked off or paid in.
    case money
    case news
    /// Likes, followers, what others posted.
    case social
    /// Advertising, and apps that want to be opened.
    case offer
    case other

    /// Those that get through until the person says otherwise.
    public static let usual: Set<NoticeKind> = [.message, .code, .alarm, .delivery, .plan, .money]
}
