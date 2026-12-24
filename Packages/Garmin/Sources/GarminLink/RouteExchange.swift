import WatchLink

/// Puts route files on the watch, one after the other. Like `AppsExchange` it does no sending itself: the conversation
/// takes `next` and hands back the watch's answers.
struct RouteExchange: Sendable {
    enum Step {
        case send(Message.Kind, [UInt8])
        case tell(SystemEvent)
    }

    /// The kind of file a route is to this watch: a FIT course. Not proven on a real one; another try changes this line.
    private static let courseFile = WatchFile.Kind(type: 128, subtype: 6)

    private var waiting: [RouteFile] = []
    private var upload: (id: String, file: FileUpload)?
    private var outbox: [Step] = []
    private var events: [RouteEvent] = []

    /// From the start of a file until the watch heard how it ended: apps, settings and syncs wait.
    var isSending: Bool { upload != nil || !outbox.isEmpty }
    /// `next` has something.
    var isDue: Bool { !outbox.isEmpty || (upload == nil && !waiting.isEmpty) }
    var deadline: Double? { upload?.file.deadline }
    /// The routes that are not on the watch yet.
    var sending: [String] { [upload?.id].compactMap(\.self) + waiting.map(\.id) }

    mutating func takeEvents() -> [RouteEvent] {
        defer { events.removeAll() }
        return events
    }

    /// One that is on its way already is not sent again.
    mutating func send(_ route: RouteFile) {
        waiting.removeAll { $0.id == route.id }
        if upload?.id != route.id { waiting.append(route) }
    }

    mutating func cancel(_ id: String) {
        waiting.removeAll { $0.id == id }
        if upload?.id == id {
            upload = nil
            outbox.append(.tell(.syncFailed))
        }
    }

    /// `number` is any that was not used before.
    mutating func next(number: UInt64, now: Double) -> Step? {
        if !outbox.isEmpty { return outbox.removeFirst() }
        guard upload == nil, !waiting.isEmpty else { return nil }
        let route = waiting.removeFirst()
        var file = FileUpload(route.bytes)
        let step = file.start(as: Self.courseFile, number: number, now: now)
        upload = (route.id, file)
        events.append(.sending(id: route.id, 0))
        return .send(step.kind, step.payload)
    }

    mutating func answered(_ kind: Message.Kind, _ verdict: UInt8, _ reader: inout ByteReader,
                           now: Double) throws(ByteReader.Truncated) {
        guard let step = try upload?.file.answered(kind, verdict, &reader, now: now) else { return settle() }
        outbox.append(.send(step.kind, step.payload))
        guard let (id, file) = upload, file.arrived > 0 else { return }
        events.append(.sending(id: id, Double(file.arrived) / Double(max(1, file.bytes.count))))
    }

    mutating func expire(now: Double) {
        upload?.file.expire(now: now)
        settle()
    }

    private mutating func settle() {
        guard let (id, file) = upload else { return }
        if let failure = file.failure {
            upload = nil
            let reason: RouteFailure = failure == .interrupted
                ? .silent(file.step) : .refused(file.step, code: file.status.code, isOutright: file.status.isOutright)
            events.append(.failed(id: id, reason))
            outbox.append(.tell(.syncFailed))
        } else if file.isDone {
            upload = nil
            events.append(.sending(id: id, 1))
            events.append(.sent(id: id))
            outbox.append(.tell(.syncComplete))
        }
    }
}
