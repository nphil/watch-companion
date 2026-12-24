import Foundation
import HomeLink
import WatchStore

/// Small pieces of data that outlive the app: the Keychain for secrets, the settings for the rest.
public protocol Vault: Sendable {
    func data(for key: String) -> Data?
    /// Nil removes it.
    func set(_ data: Data?, for key: String) throws
}

/// What the app can do for a command of Home Assistant.
public protocol CommandHands: Sendable {
    /// Shows a notification, which iOS hands on to the watch. False when notifications are off.
    func notify(id: String, title: String?, body: String) async -> Bool
    /// False when no watch rang.
    func ringWatch() async -> Bool
    /// False when no watch is connected to be read.
    func syncWatch() async -> Bool
}

/// The line to Home Assistant as screens show it.
public enum HomeState: Codable, Equatable, Sendable {
    case notSetUp
    /// Paired, nothing heard yet.
    case waiting
    case connected(lastAnswer: Date)
    case unreachable(since: Date)
    case needsAttention(HomeProblem)
}

/// Why nothing arrives until someone does something.
public enum HomeProblem: String, Codable, Sendable {
    /// The key does not fit: pair with a new link.
    case pairAgain
    /// Home Assistant still shows the pairing code: press Submit there.
    case confirmInHomeAssistant
    /// The app or the integration is too old.
    case update
    /// Home Assistant is paired with another watch.
    case wrongWatch
    /// The phone's clock is off.
    case phoneClock
    /// A fault of this app.
    case appFault
}

public enum SendReason: Sendable {
    case paired, synced, front
    /// The Bluetooth link woke the app: send only if the last time was a while ago.
    case wake
}

/// Decides when to send to Home Assistant, what its answers mean and what to do with its commands.
///
/// One instance per app.
public actor HomeService {
    public struct Snapshot: Equatable, Sendable {
        public var state: HomeState
        public var kinds: Set<DataKind>
    }

    /// The watch whose data goes there.
    public struct Source: Sendable {
        let store: WatchStore
        let isConnected: Bool

        public init(store: WatchStore, isConnected: Bool) {
            (self.store, self.isConnected) = (store, isConnected)
        }
    }

    private struct Memory: Codable {
        var state = HomeState.notSetUp
        var lastAttempt: Date?
        var off: Set<DataKind> = []
    }

    static let wakeInterval = 600.0
    /// Seconds the first contact goes on trying, and between two tries.
    static let greetingTime = 120.0, greetingPause = 2.0
    /// Seconds a question for the values of the home may take.
    public static let valuesTime = 3.0
    /// For how long an answer to it stands in when the next one gets none.
    static let valuesAge = 300.0
    private static let pairingKey = "home.pairing"
    private static let memoryKey = "home.memory"

    private let secrets: any Vault
    private let settings: any Vault
    private let hands: any CommandHands
    private let transport: any Transport
    private let now: @Sendable () -> Date
    private let pause: @Sendable (Double) async -> Void
    private var greetings = 0
    private var pairing: Pairing?
    /// True while the pairing is being replaced or removed.
    private var isSwapping = false
    private var memory: Memory
    private var link: (store: WatchStore, line: HomeLink)?
    /// The values of the home as last heard. In memory only.
    private var heard: (values: [HomeValue], at: Date)?
    /// The last exchange asked for; each one waits for the one before.
    private var running: Task<Void, Never>?

    public init(secrets: any Vault, settings: any Vault, hands: any CommandHands,
                transport: any Transport = URLSessionTransport(),
                now: @escaping @Sendable () -> Date = { Date() },
                pause: @escaping @Sendable (Double) async -> Void = { try? await Task.sleep(for: .seconds($0)) }) {
        (self.secrets, self.settings, self.hands, self.transport) = (secrets, settings, hands, transport)
        (self.now, self.pause) = (now, pause)
        memory = settings.data(for: Self.memoryKey).flatMap { try? JSONDecoder().decode(Memory.self, from: $0) }
            ?? Memory()
    }

    public var snapshot: Snapshot {
        var state = HomeState.notSetUp
        // The Keychain outlives a reinstall of the app, the rest does not.
        if load() != nil { state = memory.state == .notSetUp ? .waiting : memory.state }
        return Snapshot(state: state, kinds: kinds)
    }

    /// Where Home Assistant's own pages are. Nil when not paired.
    public var webAddress: URL? { load().flatMap { $0.externalAddress ?? $0.internalAddress } }

    private var kinds: Set<DataKind> { Set(DataKind.allCases).subtracting(memory.off) }

    /// Read when first needed, and again while there is none: the Keychain stays shut until the first unlock.
    private func load() -> Pairing? {
        if pairing == nil, !isSwapping {
            pairing = secrets.data(for: Self.pairingKey)
                .flatMap { try? Pairing(link: String(decoding: $0, as: UTF8.self)) }
        }
        return pairing
    }

    /// Takes the text of a pairing link. `greet` afterwards.
    public func pair(link text: String) async throws {
        let new = try Pairing(link: text)
        try await replacePairing {
            try secrets.set(Data(text.utf8), for: Self.pairingKey)
            pairing = new
            (memory.state, memory.lastAttempt) = (.waiting, nil)
        }
    }

    /// The first contact after pairing. The first time ever, iOS asks the person whether the app may use the local
    /// network, and refuses every connection until they have answered. So this goes on trying before it says that Home
    /// Assistant is not there.
    public func greet(_ source: Source) async {
        let start = now()
        greetings += 1
        defer { greetings -= 1 }
        repeat {
            await send(.paired, from: source)
            guard memory.state == .waiting, !Task.isCancelled else { return }
            await pause(Self.greetingPause)
        } while now().timeIntervalSince(start) < Self.greetingTime
        memory.state = .unreachable(since: now())
        save()
    }

    public func forget() async throws {
        try await replacePairing {
            try secrets.set(nil, for: Self.pairingKey)
            (memory.state, memory.lastAttempt) = (.notSetUp, nil)
        }
    }

    /// Takes effect with the next exchange.
    public func set(_ kind: DataKind, isOn: Bool) {
        if isOn { memory.off.remove(kind) } else { memory.off.insert(kind) }
        save()
    }

    /// Sends what Home Assistant lacks and does what it asks for. Cancel the task when time runs out: what has not
    /// arrived goes next time.
    public func send(_ reason: SendReason, from source: Source) async {
        guard load() != nil else { return }
        if reason == .wake, let last = memory.lastAttempt,
           (0..<Self.wakeInterval).contains(now().timeIntervalSince(last)) { return }
        memory.lastAttempt = now()
        save()
        let before = running
        let task = Task {
            await before?.value
            await exchange(source)
        }
        running = task
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    /// The marked values of the home, for the watch face and its pictures: what Home Assistant says within `seconds`,
    /// else what it said last while that is younger than five minutes, else nil. Empty when nothing is marked there, nil
    /// when not paired. It does not wait for an exchange under way, and says nothing about whether Home Assistant is there.
    public func values(from source: Source, within seconds: Double = valuesTime) async -> [HomeValue]? {
        guard let pairing = load(), let line = try? line(for: source.store, pairing) else { return nil }
        let transport = transport
        let asking = Task { try await line.values(over: transport) }
        let limit = Task {
            try await Task.sleep(for: .seconds(seconds))
            asking.cancel()
        }
        defer { limit.cancel() }
        let answer = try? await withTaskCancellationHandler { try await asking.value } onCancel: { asking.cancel() }
        // The pairing may have changed meanwhile.
        guard link?.line === line else { return nil }
        if let answer { heard = (answer, now()) }
        guard let heard, (0..<Self.valuesAge).contains(now().timeIntervalSince(heard.at)) else { return nil }
        return heard.values
    }

    /// Changes the pairing after ending what is on its way, so that nothing of the old one touches the store later.
    private func replacePairing(_ change: () throws -> Void) async throws {
        isSwapping = true
        defer { isSwapping = false }
        pairing = nil
        while let task = running {
            running = nil
            task.cancel()
            await task.value
        }
        (link, heard) = (nil, nil)
        try change()
        save()
    }

    private func exchange(_ source: Source) async {
        guard let pairing, !Task.isCancelled else { return }
        do {
            let line = try line(for: source.store, pairing)
            try await line.choose(kinds)
            var hasResults = true
            // A second round reports what became of the commands.
            while hasResults, !Task.isCancelled, self.pairing != nil, let known = source.store.knownWatch {
                var device = known.device
                device.link = Device.Link(t: Int(now().timeIntervalSince1970), isConnected: source.isConnected)
                let verdict = try await line.sync(
                    device: device, watchSynced: known.synced.map { Int($0.timeIntervalSince1970) }, over: transport)
                note(verdict.outcome)
                for command in verdict.commands {
                    let (status, detail) = await carryOut(command)
                    try await line.finished(command.id, status, detail: detail)
                }
                hasResults = !verdict.commands.isEmpty
            }
        } catch {
            memory.state = .needsAttention(.appFault)
            save()
        }
    }

    /// Kept, because a new one reports the commands under way as interrupted.
    private func line(for store: WatchStore, _ pairing: Pairing) throws -> HomeLink {
        if let link, link.store === store { return link.line }
        let line = try HomeLink(store: store, pairing: pairing, now: { [now] in Int(now().timeIntervalSince1970) })
        link = (store, line)
        return line
    }

    private func note(_ outcome: Outcome) {
        guard pairing != nil else { return }
        let state: HomeState
        switch outcome {
        case .delivered: state = .connected(lastAnswer: now())
        case .later(.setupPending): state = .needsAttention(.confirmInHomeAssistant)
        case .later(.clockSkew): state = .needsAttention(.phoneClock)
        case .later: state = .connected(lastAnswer: now())
        case .refused(.badSignature): state = .needsAttention(.pairAgain)
        case .refused(.unsupportedVersion): state = .needsAttention(.update)
        case .refused(.wrongWatch): state = .needsAttention(.wrongWatch)
        case .refused: state = .needsAttention(.appFault)
        case .noAnswer:
            // Running out of time says nothing about Home Assistant.
            if Task.isCancelled { return }
            if case .unreachable = memory.state { return }
            if greetings > 0, memory.state == .waiting { return }
            state = .unreachable(since: now())
        }
        memory.state = state
        save()
    }

    private func carryOut(_ command: Command) async -> (CommandResult.Status, String?) {
        let (isDone, problem): (Bool, String) = switch command.type {
        case "message":
            (await hands.notify(id: command.id, title: command.title, body: command.body ?? ""),
             "notifications are off")
        case "find_watch": (await hands.ringWatch(), "watch not connected")
        case "sync_now": (await hands.syncWatch(), "watch not connected")
        default: (false, "unknown command")
        }
        return isDone ? (.done, nil) : (.failed, problem)
    }

    private func save() {
        // Lost only if the disk is full; then the next launch shows an older state.
        try? settings.set(try? JSONEncoder().encode(memory), for: Self.memoryKey)
    }
}
