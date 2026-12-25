import WatchLink

/// Everything about the apps on the watch: list them, put one there, remove or open one, read and write its options, tell
/// it that there is news. One thing after the other. It does no sending itself: the conversation takes `next` and hands
/// back the watch's answers.
struct AppsExchange: Sendable {
    enum Step {
        case ask(Fields)
        case send(Message.Kind, [UInt8])
        case tell(SystemEvent)
    }

    private enum Work: Equatable, Sendable {
        case list
        case install(AppPackage)
        case remove(WatchApp)
        case open(String)
        case tell(String, [String: String])
        case readOptions(String)
        case wake(String)

        /// The watch's service that answers it: the installed apps, their options, or their messages.
        var service: Int {
            switch self {
            case .tell, .readOptions: 4
            case .wake: 24
            default: 3
            }
        }
    }

    /// The kind of file an app is, whatever it does.
    private static let appFile = WatchFile.Kind(type: 255, subtype: 17)
    /// Seconds an answer may take, or the next piece of a long one.
    private static let patience = 10.0
    /// A new app takes a moment to appear in the list.
    private static let looks = 8, pauseBetweenLooks = 2.0

    private var waiting: [Work] = []
    /// `number` is nil until the question went out.
    private var question: (work: Work, number: UInt16?, until: Double)?
    private var upload: (app: AppPackage, file: FileUpload)?
    private var unseen: (app: AppPackage, looks: Int, next: Double)?
    private var outbox: [Step] = []
    private var events: [AppsEvent] = []

    /// A file is on its way: other questions wait.
    var isUploading: Bool { upload != nil }
    /// From the start of a file until its app was seen on the watch, or the watch heard that it ends: a sync waits.
    var isInstalling: Bool { upload != nil || unseen != nil || !outbox.isEmpty }

    var deadline: Double? {
        [question?.until, upload?.file.deadline, question == nil ? unseen?.next : nil].compactMap(\.self).min()
    }

    mutating func takeEvents() -> [AppsEvent] {
        defer { events.removeAll() }
        return events
    }

    // MARK: What the app wants

    mutating func list() { add(.list) }
    mutating func open(_ id: String) { add(.open(id)) }
    mutating func readOptions(_ id: String) { add(.readOptions(id)) }
    mutating func wake(_ id: String) { add(.wake(id)) }

    /// What still waits for the same app is out of date.
    mutating func tell(_ id: String, _ options: [String: String]) {
        waiting.removeAll { if case .tell(id, _) = $0 { true } else { false } }
        waiting.append(.tell(id, options))
    }

    mutating func remove(_ app: WatchApp) {
        if app.isBuiltIn { events.append(.notRemoved(id: app.id)) } else { add(.remove(app)) }
    }

    /// A newer file for an app that still waits takes the place of the older one.
    mutating func install(_ app: AppPackage) {
        waiting.removeAll { if case .install(let other) = $0 { other.id == app.id } else { false } }
        waiting.append(.install(app))
    }

    /// Nothing happens once the whole file is there.
    mutating func cancel(_ id: String) {
        let before = waiting.count
        waiting.removeAll { if case .install(let app) = $0 { app.id == id } else { false } }
        if upload?.app.id == id {
            upload = nil
            outbox.append(.tell(.syncFailed))
        } else if waiting.count == before {
            return
        }
        events.append(.failed(id: id, .cancelled))
    }

    /// The apps that are not on the watch yet. The end of the conversation ends them.
    var installing: [String] {
        [upload?.app.id, unseen?.app.id].compactMap(\.self)
            + waiting.compactMap { if case .install(let app) = $0 { app.id } else { nil } }
    }

    private mutating func add(_ work: Work) {
        if !waiting.contains(work), question?.work != work { waiting.append(work) }
    }

    // MARK: What to send

    /// `next` has something.
    func isDue(now: Double) -> Bool {
        !outbox.isEmpty || (question == nil && upload == nil && (unseen.map { $0.next <= now } ?? !waiting.isEmpty))
    }

    /// After a question call `asked` with the number it went out under. `number` is any that was not used before.
    mutating func next(number: UInt64, now: Double) -> Step? {
        if !outbox.isEmpty { return outbox.removeFirst() }
        guard isDue(now: now) else { return nil }
        // First see whether the last app arrived.
        let work = unseen == nil ? waiting.removeFirst() : .list
        if case .install(let app) = work {
            var file = FileUpload(app.bytes)
            let step = file.start(as: Self.appFile, number: number, now: now)
            upload = (app, file)
            events.append(.sending(id: app.id, 0))
            return .send(step.kind, step.payload)
        }
        question = (work, nil, now + Self.patience)
        let message = switch work {
        case .remove(let app): Fields().with(3, Fields().with(1, data: Self.bytes(app.id)).with(2, Self.number(app.kind)))
        case .open(let id): Fields().with(9, Fields().with(1, data: Self.bytes(id)).with(2, 0))
        case .tell(let id, let options):
            Fields().with(3, Fields().with(1, data: Self.bytes(id)).with(2, data: Self.dictionary(options).bytes))
        case .readOptions(let id): Fields().with(1, Fields().with(1, data: Self.bytes(id)))
        case .wake(let id):
            Fields().with(3, Fields().with(1, "\(number)").with(2, Self.hyphened(id)).with(3, #"{"data":{"news":1},"gns":{}}"#))
        case .list, .install: Fields().with(1, Fields().with(1, 5))  // every kind
        }
        return .ask(Fields().with(work.service, message))
    }

    mutating func asked(as number: UInt16) { question?.number = number }

    // MARK: What the watch says

    /// A piece of the answer to the open question arrived.
    mutating func wait(for number: UInt16, now: Double) {
        if question?.number == number { question?.until = now + Self.patience }
    }

    /// The watch did not take the question.
    mutating func refused(_ number: UInt16, now: Double) {
        if question?.number == number { giveUp(now: now) }
    }

    mutating func expire(now: Double) {
        if let question, question.until <= now { giveUp(now: now) }
        upload?.file.expire(now: now)
        settle(now: now)
    }

    /// `message` is the watch's whole reply. False when it answers no open question.
    mutating func answered(_ number: UInt16, _ message: Fields, now: Double) -> Bool {
        guard let work = question?.work, question?.number == number, let answer = message[work.service] else { return false }
        switch work {
        case .list:
            guard let list = answer[2] else { return giveUp(now: now) }
            show(Self.list(list), now: now)
        case .remove(let app):
            events.append(answer[4]?.number(1) == 1 ? .removed(id: app.id) : .notRemoved(id: app.id))
        case .open(let id):
            events.append((answer[10]?.number(1) ?? 0) < 2 && answer.has(10) ? .opened(id: id) : .notOpened(id: id))
        case .tell(let id, _):
            events.append(.told(id: id, answer[4]?.number(2) == 1, code: answer[4]?.integer(2)))
        case .wake(let id):
            events.append(.woken(id: id, .message, answer.has(4) && answer[4]?.number(2) ?? 0 == 0))
        case .readOptions:
            // This only says whether it knows the app. The options follow in a message of their own, or came along.
            _ = heard(options: answer)
        case .install:
            break
        }
        question = nil
        return true
    }

    /// The options of an app, which the watch sends by itself after it was asked. False for any other message.
    mutating func heard(options message: Fields) -> Bool {
        guard let options = message[5], let id = options.data(1), id.count == 16 else { return false }
        var texts: [String: String] = [:]
        if let bytes = options.data(2), case .dictionary(let entries)? = WatchObject(bytes) {
            for entry in entries {
                if case .text(let key) = entry.key, case .text(let text) = entry.value { texts[key] = text }
            }
        }
        events.append(.options(id: id.map { String(format: "%02x", $0) }.joined(), texts))
        return true
    }

    /// The answer to a step of sending a file.
    mutating func answered(_ kind: Message.Kind, _ verdict: UInt8, _ reader: inout ByteReader,
                           now: Double) throws(ByteReader.Truncated) {
        guard let step = try upload?.file.answered(kind, verdict, &reader, now: now) else { return settle(now: now) }
        outbox.append(.send(step.kind, step.payload))
        guard let (app, file) = upload, file.arrived > 0 else { return }
        events.append(.sending(id: app.id, Double(file.arrived) / Double(max(1, file.bytes.count))))
    }

    // MARK: Inside

    private mutating func settle(now: Double) {
        guard let (app, file) = upload else { return }
        if let failure = file.failure {
            upload = nil
            events.append(.failed(id: app.id, failure))
            outbox.append(.tell(.syncFailed))
        } else if file.isDone {
            upload = nil
            events.append(.sending(id: app.id, 1))
            outbox.append(.tell(.syncComplete))
            unseen = (app, Self.looks, now + Self.pauseBetweenLooks / 2)
        }
    }

    private mutating func show(_ list: WatchApps, now: Double) {
        events.append(.list(list))
        guard let (app, looks, _) = unseen else { return }
        // The size tells a new version from the one before: the watch lists the exact size of the file (checked with an
        // app installed by hand, 2026-12-23).
        if list.apps.contains(where: { $0.id == app.id && $0.bytes == app.bytes.count }) {
            unseen = nil
            events.append(.installed(id: app.id))
        } else {
            lookAgain(app, looks - 1, now: now)
        }
    }

    private mutating func lookAgain(_ app: AppPackage, _ looks: Int, now: Double) {
        unseen = looks > 0 ? (app, looks, now + Self.pauseBetweenLooks) : nil
        if looks <= 0 { events.append(.failed(id: app.id, .missing)) }
    }

    @discardableResult
    private mutating func giveUp(now: Double) -> Bool {
        switch question?.work {
        case .list: if let (app, looks, _) = unseen { lookAgain(app, looks - 1, now: now) }
        case .remove(let app): events.append(.notRemoved(id: app.id))
        case .open(let id): events.append(.notOpened(id: id))
        case .tell(let id, _): events.append(.told(id: id, false, code: nil))
        case .wake(let id): events.append(.woken(id: id, .message, false))
        case .readOptions, .install, nil: break
        }
        question = nil
        return true
    }

    private static func list(_ list: Fields) -> WatchApps {
        let apps = list.list(3).compactMap { entry -> WatchApp? in
            guard let id = entry.data(1), id.count == 16, let name = entry.text(3) else { return nil }
            // Which of the watch's own activities it is; none for an app installed by hand, not there for a store app.
            let isBuiltIn = entry.number(8).map { $0 != UInt64(UInt32.max) } ?? false
            let version = entry.integer(5).flatMap { $0 > 0 ? $0 : nil }
            return WatchApp(id: id.map { String(format: "%02x", $0) }.joined(), kind: kind(entry.number(2)), name: name,
                            version: isBuiltIn ? nil : version, bytes: entry.integer(7) ?? 0, isBuiltIn: isBuiltIn)
        }
        return WatchApps(apps: apps, freeBytes: list.integer(1) ?? 0, freePlaces: list.integer(2) ?? 0)
    }

    private static func dictionary(_ options: [String: String]) -> WatchObject {
        .dictionary(options.sorted { $0.key < $1.key }.map { WatchObject.Entry(.text($0.key), .text($0.value)) })
    }

    private static let kinds: [UInt64: WatchApp.Kind] = [1: .app, 2: .widget, 3: .face, 4: .field, 7: .audio]

    private static func kind(_ number: UInt64?) -> WatchApp.Kind { number.flatMap { kinds[$0] } ?? .other }
    private static func number(_ kind: WatchApp.Kind) -> UInt64 { kinds.first { $0.value == kind }?.key ?? 1 }

    /// 01234567-89ab-cdef-0123-456789abcdef
    private static func hyphened(_ id: String) -> String {
        var out = ""
        for (i, digit) in id.enumerated() { out += [8, 12, 16, 20].contains(i) ? "-\(digit)" : "\(digit)" }
        return out
    }

    /// The bytes that 32 hex digits stand for.
    private static func bytes(_ id: String) -> [UInt8] {
        let digits = Array(id)
        return stride(from: 0, to: digits.count - 1, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
    }
}
