import Foundation
import PretendData
import WatchStore
@testable import HomeLink

let key = [UInt8](0..<32)
let pairing = Pairing(webhook: "0123abcd", key: key, internalAddress: URL(string: "http://inside.test:8123"),
                      externalAddress: URL(string: "https://outside.test"))
let device = Device(serial: "3456789012", name: "Watch", maker: "Pretend", model: "Pretend 1", productID: 4588,
                    firmware: "12.34")

/// Midnight UTC of 2025-12-21.
let unixMidnight = 1_766_275_200

/// A day of the watch: a heart rate and step total every `every` seconds.
func monitoring(day: Int, every: Int = 60, upTo: Int = 86400) -> [UInt8] {
    let start = unixMidnight + day * 86400
    let lines = stride(from: 0, to: upTo, by: every).map {
        "minute \(start + $0) \(50 + $0 / every % 30) \($0 / every + 1)\n"
    }
    return Array(("pretend \(start) 0\n" + lines.joined()).utf8)
}

/// A store in a folder that goes away with it.
final class Scratch: Sendable {
    let folder = FileManager.default.temporaryDirectory.appending(path: "home-\(UUID().uuidString)")
    let store: WatchStore

    init() throws { store = try WatchStore(folder: folder, reader: PretendReader()) }
    deinit { try? FileManager.default.removeItem(at: folder) }
}

func json(_ bodies: [Data]) -> [[String: Any]] {
    bodies.map { try! JSONSerialization.jsonObject(with: $0) as! [String: Any] }
}

/// A signed reply as the integration makes it.
func reply(_ members: [String: Any], to signature: String, time: Int) throws -> Answer {
    var members = members
    members["v"] = 1
    members["reply_to"] = signature
    let body = try JSONSerialization.data(withJSONObject: members)
    return Answer(status: 200, headers: ["x-lw-time": String(time),
                                         "x-lw-sig": pairing.signature(time: String(time), body: body)], body: body)
}

/// Stands where Home Assistant stands: checks each message and answers as told.
actor FakeHome: Transport {
    enum Mood {
        case fine, wrongSignature, wrongReplyTo, empty, serverError, lost, replyLost
    }

    var mood: [Mood] = []
    var deadHosts: Set<String> = []
    var limit = 2_097_152
    var commands: [[String: Any]] = []
    /// The bodies it took, and all it was sent.
    var taken: [Data] = [], heard: [Data] = []
    var hosts: [String] = []
    /// The marked values, nil for a LibreWatch from before there were any.
    var values: [[String: Any]]? = []
    var timeouts: [Double?] = []

    func set(mood: [Mood]) { self.mood = mood }
    func set(limit: Int) { self.limit = limit }
    func mark(_ values: [(id: String, name: String, text: String?)]?) {
        self.values = values?.map { ["id": $0.id, "name": $0.name, "text": $0.text ?? NSNull()] }
    }
    func set(dead: Set<String>) { deadHosts = dead }
    func ask(_ id: String, expiresAt: Int) {
        commands.append(["id": id, "type": "message", "created_at": 0, "expires_at": expiresAt, "body": "hi"])
    }

    var commandsWaiting: Int { commands.count }
    func types() -> [String] { json(taken).map { $0["type"] as! String } }

    /// Every sample of every batch it took, newest write winning.
    func series() -> [String: [Int: Double]] {
        var result: [String: [Int: Double]] = [:]
        for body in json(taken) {
            if let range = body["replace_range"] as? [String: Int], let named = body["series"] as? [[String: Any]] {
                for one in named {
                    let name = one["m"] as! String
                    result[name] = result[name]?.filter { $0.key < range["from"]! || $0.key >= range["to"]! }
                }
            }
            for one in body["series"] as? [[String: Any]] ?? [] {
                for sample in one["s"] as! [[NSNumber]] {
                    result[one["m"] as! String, default: [:]][sample[0].intValue] = sample[1].doubleValue
                }
            }
        }
        return result
    }

    func send(_ outgoing: Outgoing) async throws -> Answer {
        let host = outgoing.url.host()!
        hosts.append(host)
        timeouts.append(outgoing.timeout)
        guard !deadHosts.contains(host) else { throw URLError(.cannotConnectToHost) }
        heard.append(outgoing.body)
        let mood = self.mood.isEmpty ? .fine : self.mood.removeFirst()
        if mood == .lost { throw URLError(.networkConnectionLost) }
        let time = Int(outgoing.headers["X-LW-Time"]!)!
        precondition(outgoing.headers["X-LW-Sig"]
                        == pairing.signature(time: String(time), body: outgoing.body))
        let body = try JSONSerialization.jsonObject(with: outgoing.body) as! [String: Any]
        let signature = outgoing.headers["X-LW-Sig"]!
        if outgoing.body.count > limit {
            return try reply(["status": "rejected", "reason": "too_large"], to: signature, time: time)
        }
        if body["type"] as? String == "values" {
            guard let values else { return try reply(["status": "rejected", "reason": "bad_schema"], to: signature, time: time) }
            taken.append(outgoing.body)
            return try reply(["status": "ok", "values": values, "commands": commands], to: signature, time: time)
        }
        let finished = Set((body["command_results"] as? [[String: Any]] ?? []).map { $0["id"] as! String })
        var answer = try reply(["status": "ok", "commands": commands.filter { !finished.contains($0["id"] as! String) }],
                               to: signature, time: time)
        switch mood {
        case .fine, .replyLost:
            taken.append(outgoing.body)
            commands.removeAll { finished.contains($0["id"] as! String) }
            if mood == .replyLost { throw URLError(.timedOut) }
        case .wrongSignature:
            answer.headers["x-lw-sig"] = "v1=" + String(repeating: "0", count: 64)
        case .wrongReplyTo:
            answer = try reply(["status": "ok", "commands": []], to: "v1=other", time: time)
        case .empty:
            answer = Answer(status: 200, headers: [:], body: Data())
        case .serverError:
            answer.status = 500
        case .lost:
            break
        }
        return answer
    }
}
