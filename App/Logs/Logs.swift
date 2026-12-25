import Diagnostics
import Foundation
import Observation
import UIKit

/// The journal's way to the log server: what is set, what waits and when it goes (`Packages/Diagnostics` has the
/// rules). It never wakes the app and never keeps it awake: it sends on screen, or inside a moment in the background
/// that something else brought about, which it holds only for the upload itself.
@MainActor
@Observable
final class Logs {
    static let shared = Logs()

    /// The last thing heard of the server.
    enum State: Equatable {
        /// Nothing has gone yet.
        case ready
        case sent(Date)
        /// Out of reach, which is how it is away from home, or busy.
        case waits
        case needsToken, refused
        case serverSaid(Int)
    }

    enum ReportState: Equatable {
        /// The watch's settings are still being read.
        case waiting
        case packing
        case sending(Int, of: Int)
        case sent
        case failed(State)
    }

    /// As typed; the build's own until someone types something else.
    private(set) var server = ""
    private(set) var topic = ""
    private(set) var token = ""
    private(set) var isOn = false
    private(set) var isDetailed = false
    /// Nil while server and topic make no address.
    private(set) var config: NtfyConfig?
    private(set) var state = State.ready
    private(set) var isTesting = false
    var report: ReportState?
    /// A number for this launch, on every message, so that gaps show.
    let launch: Int
    @ObservationIgnored let isSample: Bool

    @ObservationIgnored private var queue = LogQueue()
    @ObservationIgnored private var pace = LogPace()
    /// The messages of this launch the server has taken.
    @ObservationIgnored private var number = 0
    /// The server said no: nothing goes until the settings change or a test gets through.
    @ObservationIgnored private var isRefused = false
    /// Goes up when the address changes: what an older upload says then counts no more.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var isSending = false
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var wake = 0.0

    private static let file = URL.applicationSupportDirectory.appending(path: "logs.queue")

    private enum Key {
        static let server = "logs.server"
        static let topic = "logs.topic"
        static let token = "logs.token"
        static let on = "logs.on"
        static let detailed = "logs.detailed"
        /// 401 or 403, or 0.
        static let refusal = "logs.refusal"
        static let launch = "logs.launch"
        static let sent = "logs.sent"
        static let blocked = "logs.blocked"
    }

    /// The server and topic a test build comes with (`Config/Brand.xcconfig`). Empty: none.
    private static func preset(_ key: String) -> String { Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "" }
    private static var isOnByDefault: Bool {
        #if targetEnvironment(simulator)
        false  // its lines would stand between those of a real iPhone
        #else
        (try? NtfyConfig.parse(server: preset("LogServer"), topic: preset("LogTopic")).get()) != nil
        #endif
    }

    private static var now: Double { Date.now.timeIntervalSince1970 }

    private init() {
        isSample = Show.asked.sample != nil
        let defaults = UserDefaults.standard
        launch = defaults.integer(forKey: Key.launch) + 1
        if isSample {
            (server, topic) = ("https://ntfy.example.org", "phone-logs")
            config = try? NtfyConfig.parse(server: server, topic: topic).get()
            isOn = true
            state = Show.asked.value == 1 ? .refused : .sent(.now - 12)
            return
        }
        defaults.set(launch, forKey: Key.launch)
        load()
        let sent = defaults.object(forKey: Key.sent) as? Double
        pace = LogPace(sent: sent, blockedUntil: defaults.double(forKey: Key.blocked))
        if let sent { state = .sent(Date(timeIntervalSince1970: sent)) }
        let refusal = defaults.integer(forKey: Key.refusal)
        if refusal != 0 { (isRefused, state) = (true, refusal == 401 ? .needsToken : .refused) }
        if isOn, let saved = try? Data(contentsOf: Self.file) {
            queue = LogQueue(saved: saved)
            if !queue.isEmpty { pace.arrived(queue.hasProblem ? .problem : .normal, at: Self.now) }
        }
    }

    private func load() {
        let defaults = UserDefaults.standard
        server = defaults.string(forKey: Key.server) ?? Self.preset("LogServer")
        topic = defaults.string(forKey: Key.topic) ?? Self.preset("LogTopic")
        token = Keychain().data(for: Key.token).map { String(decoding: $0, as: UTF8.self) } ?? ""
        isOn = defaults.object(forKey: Key.on) as? Bool ?? Self.isOnByDefault
        isDetailed = defaults.bool(forKey: Key.detailed)
        config = try? NtfyConfig.parse(server: server, topic: topic, token: token).get()
    }

    // MARK: What the page asks for

    func set(server: String, topic: String, token: String) {
        guard !isSample, (server, topic, token) != (self.server, self.topic, self.token) else { return }
        let defaults = UserDefaults.standard
        if server != self.server { defaults.set(server, forKey: Key.server) }
        if topic != self.topic { defaults.set(topic, forKey: Key.topic) }
        if token != self.token { try? Keychain().set(token.isEmpty ? nil : Data(token.utf8), for: Key.token) }
        // Stays off until switched on, also at the next launch, when there is now something to send to.
        defaults.set(isOn, forKey: Key.on)
        load()
        startOver()
    }

    func turn(on: Bool) {
        guard !isSample else { return }
        UserDefaults.standard.set(on, forKey: Key.on)
        isOn = on
        startOver()
    }

    func turnDetail(on: Bool) {
        guard !isSample else { return }
        UserDefaults.standard.set(on, forKey: Key.detailed)
        isDetailed = on
    }

    /// Back to what the build came with.
    func reset() {
        guard !isSample else { return }
        for key in [Key.server, Key.topic, Key.on, Key.detailed] { UserDefaults.standard.removeObject(forKey: key) }
        try? Keychain().set(nil, for: Key.token)
        load()
        startOver()
    }

    /// Something changed: what was refused or out of reach may work now.
    private func startOver() {
        generation += 1
        timer?.cancel()
        timer = nil
        accept()
        state = .ready
        if !isOn {
            queue = LogQueue()
            try? FileManager.default.removeItem(at: Self.file)
        }
        plan()
    }

    private func accept() {
        isRefused = false
        pace.unblock()
        UserDefaults.standard.removeObject(forKey: Key.refusal)
        UserDefaults.standard.removeObject(forKey: Key.blocked)
    }

    func test() async {
        guard !isSample, !isTesting, let config else { return }
        isTesting = true
        defer { isTesting = false }
        let (request, body) = config.post(title: Self.title, text: "launch=\(launch) test", priority: 3)
        let asked = generation
        let outcome = await NtfyClient.send(request, body: body)
        guard asked == generation else { return }
        if outcome.answer == .accepted {
            accept()
            state = .sent(.now)
            plan()
        } else {
            heard(outcome)
        }
    }

    // MARK: Lines and when they go

    /// Takes a line of the journal. Its address parts and secrets go here; whoever writes it leaves out names.
    func add(_ line: String, _ level: LogLevel) {
        guard isOn, config != nil, !isSample, level != .detail || isDetailed else { return }
        if let more = queue.add(Redactor.redact(line), level) { append(more) } else { save() }
        pace.arrived(level, at: Self.now)
        plan()
    }

    private var canSend: Bool { isOn && config != nil && !isRefused && !isSample && !queue.isEmpty }
    private var isInFront: Bool { UIApplication.shared.applicationState != .background }

    /// Sets the one timer. It only runs while the app is awake anyway.
    private func plan() {
        guard canSend, !isSending, let due = pace.due(inFront: isInFront, now: Self.now) else { return }
        if timer != nil, wake <= due { return }
        timer?.cancel()
        wake = due
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, due - Self.now)))
            guard !Task.isCancelled else { return }
            await self?.fire()
        }
    }

    private func fire() async {
        timer = nil
        // Lines written meanwhile may have moved the moment.
        if let due = pace.due(inFront: isInFront, now: Self.now), due <= Self.now + 0.1 {
            await send()
        }
        plan()
    }

    /// The app leaves the screen: what gathered there goes while it is still awake.
    func leaving() {
        guard canSend, Self.now - (pace.sent ?? 0) >= LogPace.onScreen else { return }
        Task {
            await send()
            plan()
        }
    }

    /// Inside a moment iOS gave the app for something else, just before it ends.
    func wakeEnds() async {
        guard canSend, queue.hasProblem || Self.now - (pace.sent ?? 0) >= LogPace.background else { return }
        await drain()
    }

    private func send() async {
        if isInFront { return await drain() }
        await withBackgroundTime("Log") { [weak self] in await self?.drain() }
    }

    private func drain() async {
        guard !isSending else { return }
        isSending = true
        defer { isSending = false }
        // What waits now goes, in as many messages as it takes, and problems that turn up meanwhile. Other new lines
        // wait their turn, or a busy moment would send a message for every few of them.
        let newest = queue.lines.last?.id ?? 0
        while !Task.isCancelled, canSend, let config, let oldest = queue.lines.first,
              oldest.id <= newest || queue.hasProblem,
              let message = queue.message(launch: launch, number: number + 1), pace.take(now: Self.now) {
            let isProblem = message.level == .problem
            let (request, body) = config.post(title: Self.title, text: message.text, priority: isProblem ? 3 : 1,
                                              tags: isProblem ? "warning" : nil)
            let asked = generation
            let outcome = await NtfyClient.send(request, body: body)
            // Cut off by the end of the background time, or for an address that no longer counts.
            guard asked == generation, outcome.answer != nil || !Task.isCancelled else { return }
            switch outcome.answer {
            case .accepted:
                took(message, wasTaken: true)
                pace.succeeded(at: Self.now, isEmpty: queue.isEmpty, hasProblem: queue.hasProblem)
                UserDefaults.standard.set(Self.now, forKey: Key.sent)
                state = .sent(.now)
            case .tooLarge:
                took(message, wasTaken: false)
            default:
                return heard(outcome)
            }
        }
    }

    private func took(_ message: LogQueue.Message, wasTaken: Bool) {
        number += 1
        queue.remove(message, wasTaken: wasTaken)
        save()
    }

    /// An answer that is not a yes.
    private func heard(_ outcome: NtfyClient.Outcome) {
        switch outcome.answer {
        case .needsToken: refuse(.needsToken, 401)
        case .refused: refuse(.refused, 403)
        default:
            pace.failed(at: Self.now, retryAfter: outcome.retryAfter)
            UserDefaults.standard.set(pace.blockedUntil, forKey: Key.blocked)
            state = Self.state(outcome.answer)
        }
    }

    private func refuse(_ state: State, _ status: Int) {
        (isRefused, self.state) = (true, state)
        UserDefaults.standard.set(status, forKey: Key.refusal)
    }

    static func state(_ answer: NtfyAnswer?) -> State {
        switch answer {
        case .accepted: .sent(.now)
        case .needsToken: .needsToken
        case .refused: .refused
        case .tooLarge: .serverSaid(413)
        case .later(let status) where status != 429 && status < 500: .serverSaid(status)
        case .later, nil: .waits
        }
    }

    // MARK: The file of waiting lines

    private func append(_ data: Data) {
        if let handle = try? FileHandle(forWritingTo: Self.file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: Self.file)
        }
    }

    private func save() {
        if queue.isEmpty, queue.missing == 0 {
            try? FileManager.default.removeItem(at: Self.file)
        } else {
            try? queue.saved.write(to: Self.file, options: .atomic)
        }
    }

    // MARK: Who is sending

    /// The title of every message: app, build and the kind of phone.
    static let title: String = {
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "App"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        var info = utsname()
        uname(&info)
        let machine = withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return "\(name) \(build), \(PhoneKind.name(machine))"
    }()
}
