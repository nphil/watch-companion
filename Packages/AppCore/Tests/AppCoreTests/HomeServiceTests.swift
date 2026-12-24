import Foundation
import PretendData
import Synchronization
import Testing
import WatchLink
import WatchStore
@testable import AppCore
@testable import HomeLink

private let key = String(repeating: "A", count: 43)
private let pairingLink = "librewatch://pair?v=1&hook=abc&key=\(key)&ext=https%3A%2F%2Fhome.test"

private final class Clock: Sendable {
    private let seconds = Mutex(1_766_361_600.0)
    var now: Date { Date(timeIntervalSince1970: seconds.withLock { $0 }) }
    func pass(_ time: Double) { seconds.withLock { $0 += time } }
}

private final class Memory: Vault {
    private let values = Mutex<[String: Data]>([:])
    func data(for key: String) -> Data? { values.withLock { $0[key] } }
    func set(_ data: Data?, for key: String) { values.withLock { $0[key] = data } }
}

private actor Hands: CommandHands {
    private(set) var done: [String] = []
    func notify(id: String, title: String?, body: String) -> Bool { done.append("message \(body)"); return true }
    func ringWatch() -> Bool { done.append("ring"); return false }
    func syncWatch() -> Bool { done.append("sync"); return true }
}

/// Takes what it is sent and answers as the integration does.
private actor Home: Transport {
    var isAway = false
    var isSlow = false
    var commands: [[String: Any]] = []
    private(set) var bodies: [[String: Any]] = []
    private(set) var asked = 0

    func set(away: Bool) { isAway = away }
    func set(slow: Bool) { isSlow = slow }
    func ask(_ id: String, _ type: String) {
        commands.append(["id": id, "type": type, "created_at": 0, "expires_at": Int.max / 2, "body": "hi"])
    }

    var heartSamples: Int {
        Set(bodies.flatMap { $0["series"] as? [[String: Any]] ?? [] }.filter { $0["m"] as? String == "heart_rate" }
            .flatMap { $0["s"] as! [[NSNumber]] }.map { $0[0].intValue }).count
    }

    var reports: [String] {
        bodies.flatMap { $0["command_results"] as? [[String: Any]] ?? [] }.map { "\($0["id"]!) \($0["status"]!)" }
    }

    func send(_ outgoing: Outgoing) async throws -> Answer {
        asked += 1
        if isSlow { try await Task.sleep(for: .seconds(30)) }
        guard !isAway else { throw URLError(.cannotConnectToHost) }
        let body = try JSONSerialization.jsonObject(with: outgoing.body) as! [String: Any]
        bodies.append(body)
        let finished = Set((body["command_results"] as? [[String: Any]] ?? []).map { $0["id"] as! String })
        commands.removeAll { finished.contains($0["id"] as! String) }
        var members: [String: Any] = [
            "v": 1, "status": "ok", "reply_to": outgoing.headers["X-LW-Sig"]!, "commands": commands,
        ]
        if body["type"] as? String == "values" { members["values"] = [["id": "a", "name": "Garage", "text": "Closed"]] }
        let reply = try JSONSerialization.data(withJSONObject: members)
        let time = outgoing.headers["X-LW-Time"]!
        let signature = try Pairing(link: pairingLink).signature(time: time, body: reply)
        return Answer(status: 200, headers: ["X-LW-Time": time, "X-LW-Sig": signature], body: reply)
    }
}

/// The app's surroundings; `start` is one launch of it.
private final class Phone: Sendable {
    let folder = FileManager.default.temporaryDirectory.appending(path: "service-\(UUID().uuidString)")
    let clock = Clock(), secrets = Memory(), settings = Memory(), hands = Hands(), home = Home()

    deinit { try? FileManager.default.removeItem(at: folder) }

    func store() throws -> WatchStore {
        let store = try Stores(in: folder).store(serial: "7", reader: PretendReader())
        try store.remember(WatchIdentity(maker: "Pretend", model: "1", name: "Watch", serial: "7", firmware: "1"))
        return store
    }

    /// `pausing` runs in the pauses between two tries, after their time has passed.
    func start(pausing: @escaping @Sendable () async -> Void = {}) -> HomeService {
        HomeService(secrets: secrets, settings: settings, hands: hands, transport: home, now: { [clock] in clock.now },
                    pause: { [clock] seconds in
                        clock.pass(seconds)
                        await pausing()
                    })
    }

    /// `count` minutes of heart rate, in the store.
    func wear(_ store: WatchStore, minutes count: Int) throws {
        let start = 1_766_275_200
        let lines = (0..<count).map { "minute \(start + $0 * 60) 60 \($0 + 1)\n" }.joined()
        try store.importFile(Array("pretend \(start) 0\n\(lines)".utf8), defaultUTCOffset: 0)
    }
}

struct HomeServiceTests {
    @Test func valuesOfTheHomeStandInForFiveMinutesWhenItDoesNotAnswer() async throws {
        let phone = Phone(), service = phone.start(), store = try phone.store()
        let source = HomeService.Source(store: store, isConnected: true)
        let garage = [HomeValue(id: "a", name: "Garage", text: "Closed")]
        #expect(await service.values(from: source) == nil)
        #expect(await phone.home.asked == 0)
        try await service.pair(link: pairingLink)
        #expect(await service.values(from: source) == garage)
        // Asking says nothing about whether Home Assistant is there.
        #expect(await service.snapshot.state == .waiting)

        await phone.home.set(slow: true)
        phone.clock.pass(299)
        #expect(await service.values(from: source, within: 0.05) == garage)
        await phone.home.set(slow: false)
        await phone.home.set(away: true)
        phone.clock.pass(1)
        #expect(await service.values(from: source) == nil)
        #expect(await service.snapshot.state == .waiting)

        await phone.home.set(away: false)
        #expect(await service.values(from: source) == garage)
        try await service.forget()
        #expect(await service.values(from: source) == nil)
    }

    @Test func awayForADayAndBack() async throws {
        let phone = Phone(), service = phone.start(), store = try phone.store()
        let source = HomeService.Source(store: store, isConnected: true)
        #expect(await service.snapshot.state == .notSetUp)
        try await service.pair(link: pairingLink)
        try phone.wear(store, minutes: 10)
        await service.send(.paired, from: source)
        #expect(await service.snapshot.state == .connected(lastAnswer: phone.clock.now))

        await phone.home.set(away: true)
        phone.clock.pass(60)
        let left = phone.clock.now
        try phone.wear(store, minutes: 20)
        await service.send(.synced, from: source)
        phone.clock.pass(86_400)
        await service.send(.wake, from: source)
        #expect(await service.snapshot.state == .unreachable(since: left))

        // The app was killed meanwhile.
        await phone.home.set(away: false)
        phone.clock.pass(600)
        let again = phone.start()
        await again.send(.wake, from: source)
        #expect(await again.snapshot.state == .connected(lastAnswer: phone.clock.now))
        #expect(await phone.home.heartSamples == 20)
        #expect(try store.pending(.homeAssistant, limit: 1).isEmpty)

        // The link wakes the app often; that alone sends at most every ten minutes.
        let asked = await phone.home.asked
        phone.clock.pass(599)
        await again.send(.wake, from: source)
        #expect(await phone.home.asked == asked)
        await again.send(.front, from: source)
        #expect(await phone.home.asked > asked)
    }

    /// iOS refuses connections at home until the person has answered its question about the local network.
    @Test func theFirstContactWaitsForThePersonsYes() async throws {
        let phone = Phone(), store = try phone.store()
        let source = HomeService.Source(store: store, isConnected: true)
        let yes = phone.clock.now.addingTimeInterval(30)
        let service = phone.start { [clock = phone.clock, home = phone.home] in
            if clock.now >= yes { await home.set(away: false) }
        }
        await phone.home.set(away: true)
        try await service.pair(link: pairingLink)
        await service.greet(source)
        #expect(await service.snapshot.state == .connected(lastAnswer: yes))
    }

    @Test func theFirstContactGivesUpAfterAWhile() async throws {
        let phone = Phone(), service = phone.start(), store = try phone.store()
        let start = phone.clock.now
        await phone.home.set(away: true)
        try await service.pair(link: pairingLink)
        await service.greet(HomeService.Source(store: store, isConnected: true))
        #expect(await service.snapshot.state == .unreachable(since: start.addingTimeInterval(HomeService.greetingTime)))
    }

    @Test func commandsAreDoneOnceAndReported() async throws {
        let phone = Phone(), service = phone.start(), store = try phone.store()
        let source = HomeService.Source(store: store, isConnected: true)
        try await service.pair(link: pairingLink)
        await phone.home.ask("m", "message")
        await phone.home.ask("f", "find_watch")
        await phone.home.ask("s", "sync_now")
        await phone.home.ask("x", "dance")
        await service.send(.front, from: source)
        #expect(await phone.home.reports.sorted() == ["f failed", "m done", "s done", "x failed"])

        // Listed again, as when the report got lost, and the app is new.
        await phone.home.ask("m", "message")
        await service.set(.sleep, isOn: false)
        let again = phone.start()
        await again.send(.front, from: source)
        #expect(await phone.hands.done == ["message hi", "ring", "sync"])
        #expect(await again.snapshot.kinds == [.heart, .steps, .activities, .battery])
        try await again.forget()
        #expect(await again.snapshot.state == .notSetUp)
        #expect(phone.secrets.data(for: "home.pairing") == nil)
    }
}
