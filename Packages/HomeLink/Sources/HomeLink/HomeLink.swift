import Foundation
import WatchStore

/// The line to Home Assistant: the protocol of the LibreWatch integration.
///
/// One instance per app.
public actor HomeLink {
    private let store: WatchStore
    private let pairing: Pairing
    private let now: @Sendable () -> Int
    private var state: State
    /// The plain http address that proved to be Home Assistant, and until when that counts.
    private var proven: (isInternal: Bool, until: Int)?

    /// What must survive a restart, kept in the store.
    struct State: Codable, Equatable {
        /// Which pairing this belongs to.
        var pairing = ""
        /// Which address answered last, nil before the first answer.
        var isInternal: Bool?
        /// Commands taken on, with their expiry: never handed out twice.
        var taken: [String: Int] = [:]
        /// Handed to the app and not finished yet.
        var open: Set<String> = []
        /// Still to be reported.
        var results: [CommandResult] = []
        /// The last hello Home Assistant took.
        var hello: String?
        /// Everything ever announced; Home Assistant never takes a capability back.
        var capabilities: Set<String> = []
        var actionsRev: String?
        var batchLimit = HomeLink.batchLimit
        /// Kinds switched off, each with the last change sent before that.
        var off: [DataKind: Int] = [:]
    }

    /// The contract allows 2 MiB; smaller pieces get through a poor connection.
    static let batchLimit = 500_000
    private static let stateKey = "home.state"

    public init(store: WatchStore, pairing: Pairing,
                now: @escaping @Sendable () -> Int = { Int(Date().timeIntervalSince1970) }) throws {
        (self.store, self.pairing, self.now) = (store, pairing, now)
        let saved = try store.value(for: Self.stateKey)
            .flatMap { try? JSONDecoder().decode(State.self, from: Data($0.utf8)) }
        let identity = Pairing.sha256(Data(pairing.webhook.utf8))
        var state = saved ?? State()
        if state.pairing != identity {
            // Another pairing may be another Home Assistant: it gets everything.
            state = State(pairing: identity)
            try store.reset(.homeAssistant)
        }
        // The app went away while it was doing these; doing them again might ring or notify twice.
        state.results += state.open.map { CommandResult(id: $0, status: .failed, detail: "interrupted") }
        state.open = []
        self.state = state
        if state != saved { try store.set(try Batch.encode(state), for: Self.stateKey) }
    }

    // MARK: What goes there

    private var kinds: Set<DataKind> { Set(DataKind.allCases).subtracting(state.off.keys) }

    /// Only these kinds are sent from now on; all of them until this is called. A kind switched on again gets what
    /// was left out.
    public func choose(_ kinds: Set<DataKind>) throws {
        let before = state.off
        for kind in DataKind.allCases {
            if !kinds.contains(kind) {
                if state.off[kind] == nil { state.off[kind] = try store.confirmed(.homeAssistant) }
            } else if let since = state.off.removeValue(forKey: kind) {
                try store.rewind(.homeAssistant, to: since)
            }
        }
        if state.off != before { try save() }
    }

    // MARK: One message at a time

    /// The next message to send, nil when there is nothing to say. `ping` asks for one even then, to report
    /// battery and link and to fetch commands. `watchSynced` is when the watch was last read.
    func prepare(device: Device, watchSynced: Int? = nil, ping: Bool = false) throws -> Outgoing? {
        var capabilities = try store.capabilities()
        if device.battery != nil { capabilities.insert("battery") }
        if !capabilities.isSubset(of: state.capabilities) {
            state.capabilities.formUnion(capabilities)
            try save()
        }
        var device = device
        if !kinds.contains(.battery) { device.battery = nil }
        var about = device
        (about.battery, about.link) = (nil, nil)
        let names = state.capabilities.subtracting(state.off.keys.flatMap(\.capabilities)).sorted()
        let hello = Pairing.sha256(Data((try Batch.encode(about) + names.joined(separator: ",")).utf8))
        let json = try Batch.encode(device)

        if state.hello != hello {
            var outgoing = try message(.hello, ["\"device\":\(json)", "\"capabilities\":\(try Batch.encode(names))"])
            outgoing.ticket.hello = hello
            return outgoing
        }
        let sync = watchSynced.map { "\"sync\":{\"completed_at\":\($0)}" }
        if let batch = try Batch.next(from: store, now: now(), limit: state.batchLimit, kinds: kinds) {
            var outgoing = try message(
                .batch, ["\"batch_id\":\"\(batch.id)\"", "\"device\":\(json)", sync, batch.content])
            outgoing.ticket.through = batch.through
            return outgoing
        }
        guard ping || !state.results.isEmpty else { return nil }
        return try message(.ping, ["\"device\":\(json)", sync])
    }

    private func message(_ kind: Ticket.Kind, _ members: [String?]) throws -> Outgoing {
        let type = switch kind {
        case .action: "action_run"
        case .question: "actions"
        default: kind.rawValue
        }
        var all = ["\"v\":1", "\"type\":\"\(type)\""] + members.compactMap { $0 }
        let results = kind == .question || kind == .values ? [] : Array(state.results.prefix(100))
        if !results.isEmpty { all.append("\"command_results\":\(try Batch.encode(results))") }
        let body = Data(("{" + all.joined(separator: ",") + "}").utf8)

        let time = String(now())
        let signature = pairing.signature(time: time, body: body)
        var isInternal = state.isInternal ?? !(isEncrypted(isInternal: false) && !isEncrypted(isInternal: true))
        if address(isInternal: isInternal) == nil { isInternal.toggle() }
        guard let base = address(isInternal: isInternal) else { throw Pairing.LinkError.notAPairingLink }
        var ticket = Ticket(kind: kind, signature: signature, isInternal: isInternal)
        ticket.results = results.map(\.id)
        return Outgoing(
            url: base.appending(path: "api/webhook/\(pairing.webhook)"),
            headers: ["Content-Type": "application/json", "X-LW-Time": time, "X-LW-Sig": signature],
            body: body, ticket: ticket)
    }

    private func address(isInternal: Bool) -> URL? {
        isInternal ? pairing.internalAddress : pairing.externalAddress
    }

    private func isEncrypted(isInternal: Bool) -> Bool {
        address(isInternal: isInternal)?.scheme == "https"
    }

    /// The reply in an answer, if it is Home Assistant's and to this message.
    private func reply(in answer: Answer, to ticket: Ticket) -> Reply? {
        guard answer.status == 200, !answer.body.isEmpty, let time = answer.header("X-LW-Time"),
              let signature = answer.header("X-LW-Sig"),
              pairing.verifies(signature: signature, time: time, body: answer.body),
              let reply = try? JSONDecoder().decode(Reply.self, from: answer.body), reply.replyTo == ticket.signature
        else { return nil }
        return reply
    }

    /// Checks the answer to a message and acts on it.
    func judge(_ answer: Answer, to ticket: Ticket) throws -> (verdict: Verdict, reply: Reply?) {
        guard let reply = reply(in: answer, to: ticket) else { return (Verdict(outcome: .noAnswer), nil) }

        // An encrypted address stays the first choice, also when only the plain one answered.
        if isEncrypted(isInternal: ticket.isInternal) || !isEncrypted(isInternal: !ticket.isInternal) {
            state.isInternal = ticket.isInternal
        }
        let reason = reply.reason.flatMap(Reason.init(rawValue:)) ?? .unknown
        var verdict: Verdict
        switch reply.status {
        case "ok", "duplicate":
            verdict = Verdict(outcome: .delivered)
            if let through = ticket.through { try store.confirm(.homeAssistant, through: through) }
            if let hello = ticket.hello { state.hello = hello }
        case "retry":
            verdict = Verdict(outcome: .later(reason))
        case "rejected" where reason == .tooLarge && state.batchLimit > 2000:
            state.batchLimit /= 2
            verdict = Verdict(outcome: .later(reason))
        case "rejected":
            verdict = Verdict(outcome: .refused(reason))
        default:
            verdict = Verdict(outcome: .noAnswer)
        }

        // Only asked for the watch face: commands wait for a message whose sender does them.
        if ticket.kind == .values { return (verdict, reply) }

        // Only a message that was processed lists the commands. A result that went along and whose command is
        // not listed any more has arrived.
        if let commands = reply.commands {
            let waiting = Set(commands.map(\.id))
            state.results.removeAll { ticket.results.contains($0.id) && !waiting.contains($0.id) }
            let time = now()
            state.taken = state.taken.filter { $0.value > time - 86400 || waiting.contains($0.key) }
            for command in commands where state.taken[command.id] == nil {
                state.taken[command.id] = command.expiresAt
                if command.expiresAt <= time {
                    state.results.append(CommandResult(id: command.id, status: .expired))
                } else {
                    state.open.insert(command.id)
                    verdict.commands.append(command)
                }
            }
        }
        if let rev = reply.actionsRev, rev != state.actionsRev {
            verdict.actionsChanged = true
            state.actionsRev = rev
        }
        // Saved before the commands leave this method: a restart must not hand them out again.
        try save()
        return (verdict, reply)
    }

    private func save() throws {
        try store.set(try Batch.encode(state), for: Self.stateKey)
    }

    // MARK: Commands

    /// Reports what became of a command; it travels with the next message.
    public func finished(_ id: String, _ status: CommandResult.Status, detail: String? = nil) throws {
        guard state.open.remove(id) != nil else { return }
        state.results.append(CommandResult(id: id, status: status, detail: detail))
        try save()
    }

    // MARK: Whole exchanges

    /// Sends until Home Assistant has everything, or something stops it. The commands of all answers are in the
    /// result; finish each and call `sync` again, or let the next one report them.
    public func sync(device: Device, watchSynced: Int? = nil, over transport: some Transport) async throws -> Verdict {
        var total = Verdict(outcome: .delivered)
        var hasSpoken = false
        while let outgoing = try prepare(device: device, watchSynced: watchSynced, ping: !hasSpoken) {
            // A ping only carries results; one is enough.
            if outgoing.ticket.kind == .ping, hasSpoken { break }
            hasSpoken = true
            let limit = state.batchLimit
            let (verdict, _) = try await exchange(outgoing, over: transport)
            total.outcome = verdict.outcome
            total.commands += verdict.commands
            total.actionsChanged = total.actionsChanged || verdict.actionsChanged
            // Too large a batch is built again, smaller.
            if verdict.outcome != .delivered, state.batchLimit == limit { break }
        }
        return total
    }

    /// Sends one message, to the other address too if the first does not answer.
    private func exchange(_ outgoing: Outgoing, over transport: some Transport) async throws
        -> (verdict: Verdict, reply: Reply?) {
        var outgoing = outgoing
        for attempt in 1...2 {
            if try await isHome(outgoing, over: transport), let answer = try? await transport.send(outgoing) {
                let judged = try judge(answer, to: outgoing.ticket)
                if judged.verdict.outcome != .noAnswer { return judged }
            }
            guard attempt == 1, let base = address(isInternal: !outgoing.ticket.isInternal) else { break }
            // The same signed bytes, so that Home Assistant knows a repeat for what it is.
            outgoing.url = base.appending(path: "api/webhook/\(pairing.webhook)")
            outgoing.ticket.isInternal.toggle()
        }
        return (Verdict(outcome: .noAnswer), nil)
    }

    /// On another network a plain http address can be a stranger's machine. It gets nothing personal before it has
    /// answered an empty question with Home Assistant's signature. That holds for a minute.
    private func isHome(_ outgoing: Outgoing, over transport: some Transport) async throws -> Bool {
        let isInternal = outgoing.ticket.isInternal
        if isEncrypted(isInternal: isInternal) { return true }
        if let proven, proven.isInternal == isInternal, now() < proven.until { return true }
        var question = try message(.question, [])
        question.timeout = outgoing.timeout
        if question.ticket.isInternal != isInternal, let base = address(isInternal: isInternal) {
            question.url = base.appending(path: "api/webhook/\(pairing.webhook)")
        }
        guard let answer = try? await transport.send(question), reply(in: answer, to: question.ticket) != nil
        else { return false }
        proven = (isInternal, now() + 60)
        return true
    }

    // MARK: Values for the watch face

    /// Each address gets this long when the watch is waiting for its face.
    static let valuesTryTime = 2.0

    /// The marked values of the home, none from a LibreWatch that does not know them, nil when Home Assistant does not
    /// answer. Nothing else comes of asking: nothing is saved and no command is taken.
    public func values(over transport: some Transport) async throws -> [HomeValue]? {
        var outgoing = try message(.values, [])
        outgoing.timeout = Self.valuesTryTime
        let (verdict, reply) = try await exchange(outgoing, over: transport)
        return switch verdict.outcome {
        case .delivered: reply?.values ?? []
        case .refused(.badSchema): []
        default: nil
        }
    }

    // MARK: Home actions

    /// The list for the watch's Home page, nil when Home Assistant does not answer.
    public func actions(over transport: some Transport) async throws -> [HomeAction]? {
        let (verdict, reply) = try await exchange(try message(.actions, []), over: transport)
        return verdict.outcome == .delivered ? reply?.items : nil
    }

    public enum ActionResult: Equatable, Sendable {
        /// With the item's state as it is now, which may still be the old one.
        case done(HomeAction?)
        case failed(String?)
        case rejected(Reason)
        /// It did not get there or cannot run now. It is not queued: tell the user.
        case notRun(Outcome)
    }

    /// Runs one action now. `confirmed` when the user agreed to an item that asks for it.
    public func run(_ item: String, command: String, confirmed: Bool,
                    over transport: some Transport) async throws -> ActionResult {
        let request = UUID().uuidString.lowercased()
        let outgoing = try message(.action, [
            "\"item\":\(try Batch.encode(item))", "\"command\":\(try Batch.encode(command))",
            "\"confirmed\":\(confirmed)", "\"request_id\":\"\(request)\"",
        ])
        let (verdict, reply) = try await exchange(outgoing, over: transport)
        return switch (reply?.result, verdict.outcome) {
        case ("done", _): .done(reply?.item)
        case ("failed", _): .failed(reply?.detail)
        case ("rejected", _), (_, .refused): .rejected(reply?.reason.flatMap(Reason.init(rawValue:)) ?? .unknown)
        default: .notRun(verdict.outcome)
        }
    }
}
