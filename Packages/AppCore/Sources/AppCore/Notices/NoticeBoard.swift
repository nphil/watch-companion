import Foundation

/// Which notifications the watch gets: the person's rules, and what became of the last ones. A value: whoever holds it
/// keeps it on disk.
public struct NoticeBoard: Codable, Equatable, Sendable {
    /// What an app's notifications have to be to get through.
    public enum AppRule: String, Codable, CaseIterable, Sendable {
        /// Of a kind that gets through.
        case byKind
        case always, never
    }

    public enum Verdict: String, Codable, Sendable {
        /// It goes to the watch.
        case shown
        /// Its kind, or its app, does not get through.
        case kindIsOff, appIsOff
        /// The iPhone was in use, and shows it itself.
        case inUse
        /// The same one came a moment ago.
        case again
        /// It would have gone, and no watch was there.
        case missed

        public var isHeld: Bool { self != .shown }
    }

    public struct Entry: Codable, Equatable, Identifiable, Sendable {
        public var id: UInt32
        public var notice: PhoneNotice
        /// Nil: nobody could tell. Such a one gets through, as nothing that matters may be lost.
        public var kind: NoticeKind?
        public var verdict: Verdict
        /// The person said what it is.
        public var isCorrected = false
    }

    public struct App: Codable, Equatable, Identifiable, Sendable {
        /// Its bundle identifier.
        public var id: String
        public var name: String
        public var last: Date
    }

    /// Today's counts.
    struct Day: Codable, Equatable, Sendable {
        var start: Date
        var shown = 0, held = 0
    }

    private static let mostEntries = 150, mostCorrections = 12
    private static let entriesLast: TimeInterval = 2 * 24 * 3600
    /// The same words again within this time are one notification.
    private static let repeatTime: TimeInterval = 60
    /// Whoever writes several times in a row takes one place on the watch.
    private static let flowTime: TimeInterval = 30

    public private(set) var kinds = NoticeKind.usual
    /// Nothing goes to the watch while the iPhone is unlocked.
    public var waitsWhileInUse = false
    /// Apps with a rule of their own.
    public private(set) var rules: [String: AppRule] = [:]
    /// Those that have sent something, newest first.
    public private(set) var apps: [App] = []
    /// Newest first.
    public private(set) var entries: [Entry] = []
    /// What the person said about single ones, for the next that are like them. Newest first.
    public private(set) var corrections: [Entry] = []
    private var day: Day?
    private var lastID: UInt32 = 0

    public init() {}

    // MARK: Rules

    public func rule(for app: String) -> AppRule { rules[app] ?? .byKind }

    public mutating func set(_ rule: AppRule, for app: String) { rules[app] = rule == .byKind ? nil : rule }

    public mutating func set(_ kind: NoticeKind, passes: Bool) {
        if passes { kinds.insert(kind) } else { kinds.remove(kind) }
    }

    /// The person says what one is.
    public mutating func correct(_ id: UInt32, to kind: NoticeKind) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        (entries[i].kind, entries[i].isCorrected) = (kind, true)
        corrections.removeAll { $0.id == id }
        corrections.insert(entries[i], at: 0)
        corrections.removeLast(max(0, corrections.count - Self.mostCorrections))
    }

    // MARK: What comes in

    /// Whether anything hangs on its kind: only then is it worth finding out.
    public func needsKind(_ notice: PhoneNotice) -> Bool { rule(for: notice.app) == .byKind }

    /// Decides about a notification and remembers it. One that is `shown` goes to the watch under the entry's number, which
    /// is that of the one before when the same person goes on writing.
    public mutating func take(_ notice: PhoneNotice, kind: NoticeKind?, isInUse: Bool = false, now: Date,
                              calendar: Calendar = .current) -> Entry {
        meet(notice, now)
        let same = entries.first { $0.notice.app == notice.app && $0.notice.title == notice.title }
        let isAgain = same.map { $0.notice.text == notice.text && now.timeIntervalSince($0.notice.time) < Self.repeatTime } ?? false
        var verdict: Verdict = switch rule(for: notice.app) {
        case _ where isAgain: .again
        case .always: .shown
        case .never: .appIsOff
        case .byKind: passes(kind, isUrgent: notice.isUrgent) ? .shown : .kindIsOff
        }
        if verdict == .shown, isInUse, waitsWhileInUse { verdict = .inUse }
        let goesOn = verdict == .shown && !notice.title.isEmpty && same?.verdict == .shown
            && now.timeIntervalSince(same?.notice.time ?? .distantPast) < Self.flowTime
        lastID = max(lastID &+ 1, UInt32(clamping: Int(now.timeIntervalSince1970)))
        let entry = Entry(id: goesOn ? same?.id ?? lastID : lastID, notice: notice, kind: kind, verdict: verdict)
        guard !isAgain else { return entry }  // it is there already
        if goesOn { entries.removeAll { $0.id == entry.id } }
        entries.insert(entry, at: 0)
        entries.removeAll { now.timeIntervalSince($0.notice.time) > Self.entriesLast }
        entries.removeLast(max(0, entries.count - Self.mostEntries))
        count(isShown: verdict == .shown, now, calendar)
        return entry
    }

    /// What nobody can tell gets through, as may anything its app calls time sensitive and that is of no clear kind.
    private func passes(_ kind: NoticeKind?, isUrgent: Bool) -> Bool {
        guard let kind else { return true }
        return kinds.contains(kind) || (isUrgent && kind == .other)
    }

    /// No watch took it.
    public mutating func missed(_ id: UInt32) {
        guard let i = entries.firstIndex(where: { $0.id == id }), entries[i].verdict == .shown else { return }
        entries[i].verdict = .missed
        day?.shown -= 1
        day?.held += 1
    }

    /// How many got through today, and how many did not.
    public func today(_ now: Date, calendar: Calendar = .current) -> (shown: Int, held: Int) {
        guard let day, calendar.isDate(day.start, inSameDayAs: now) else { return (0, 0) }
        return (day.shown, day.held)
    }

    private mutating func count(isShown: Bool, _ now: Date, _ calendar: Calendar) {
        if day.map({ !calendar.isDate($0.start, inSameDayAs: now) }) ?? true { day = Day(start: now) }
        if isShown { day?.shown += 1 } else { day?.held += 1 }
    }

    private mutating func meet(_ notice: PhoneNotice, _ now: Date) {
        guard !notice.app.isEmpty else { return }
        let known = apps.first { $0.id == notice.app }?.name
        apps.removeAll { $0.id == notice.app }
        apps.insert(App(id: notice.app, name: notice.appName ?? known ?? notice.source, last: now), at: 0)
    }
}
