import Foundation
import Testing
import WatchStore
@testable import HomeLink

/// The integration's own test vectors (`contract/`, copied from it), seen from the client's side.
struct ContractTests {
    struct Vector: Decodable {
        struct Result: Decodable {
            var status: String
            var reason: String?
            var result: String?
        }

        var time: String
        var body: String?
        var body_spaces: Int?
        var signature: String
        var reply: Result
    }

    struct Shared: Decodable {
        struct Signed: Decodable { var time, body, signature: String }

        var key, webhook_id, pairing_link: String
        var reply_signature: Signed
    }

    static let folder = Bundle.module.url(forResource: "contract", withExtension: nil)!
    static let names = try! FileManager.default.contentsOfDirectory(atPath: folder.path)
        .filter { $0.hasSuffix(".json") && $0 != "_shared.json" }.sorted()

    static func read<T: Decodable>(_ name: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(contentsOf: folder.appending(path: name)))
    }

    @Test func linkAndReplySignature() throws {
        let shared: Shared = try Self.read("_shared.json")
        let read = try Pairing(link: shared.pairing_link)
        #expect(read.webhook == shared.webhook_id && read.key == key)
        #expect(read.internalAddress?.absoluteString == "http://homeassistant.local:8123")
        #expect(read.externalAddress?.absoluteString == "https://example.org")
        let signed = shared.reply_signature
        #expect(read.verifies(signature: signed.signature, time: signed.time, body: Data(signed.body.utf8)))
        #expect(!read.verifies(signature: signed.signature, time: signed.time + "0", body: Data(signed.body.utf8)))
        #expect(throws: Pairing.LinkError.unsupportedVersion) {
            try Pairing(link: shared.pairing_link.replacingOccurrences(of: "v=1", with: "v=2"))
        }
        #expect(throws: Pairing.LinkError.notAPairingLink) { try Pairing(link: "https://example.org") }
    }

    @Test(arguments: names) func replay(_ name: String) async throws {
        let vector: Vector = try Self.read(name)
        let body = vector.body.map { Data($0.utf8) } ?? Data(repeating: 32, count: vector.body_spaces!)
        // The same bytes give the same signature, except where the vector is about a wrong one.
        #expect((pairing.signature(time: vector.time, body: body) == vector.signature) == (name != "bad_signature.json"))

        let scratch = try Scratch(), time = Int(vector.time)!
        try scratch.store.importFile(monitoring(day: 0, upTo: 600), defaultUTCOffset: 0)
        let last = try #require(try scratch.store.pending(.homeAssistant, limit: 100).last).number
        let home = try HomeLink(store: scratch.store, pairing: pairing, now: { time })
        var ticket = Ticket(kind: .batch, signature: vector.signature, isInternal: true)
        ticket.through = last

        var members: [String: Any] = ["status": vector.reply.status, "commands": [Any]()]
        members["reason"] = vector.reply.reason
        let good = try reply(members, to: vector.signature, time: time)
        var badSignature = good, otherStatus = good, changed = good
        badSignature.headers["x-lw-sig"] = "v1=" + String(repeating: "0", count: 64)
        otherStatus.status = 502
        changed.body.append(32)
        let empty = Answer(status: 200, headers: [:], body: Data())
        let other = try reply(members, to: "v1=" + String(repeating: "1", count: 64), time: time)
        for bad in [badSignature, otherStatus, changed, empty, other] {
            #expect(try await home.judge(bad, to: ticket).verdict.outcome == .noAnswer)
        }
        #expect(try scratch.store.confirmed(.homeAssistant) == 0)

        let outcome = try await home.judge(good, to: ticket).verdict.outcome
        let delivered = ["ok", "duplicate"].contains(vector.reply.status)
        let reason = vector.reply.reason.flatMap(Reason.init(rawValue:))
        #expect(reason != nil || vector.reply.reason == nil)
        let expected: Outcome = switch vector.reply.status {
        case "retry": .later(reason!)
        case "rejected" where reason == .tooLarge: .later(.tooLarge)
        case "rejected": .refused(reason!)
        default: .delivered
        }
        #expect(outcome == expected)
        #expect(try scratch.store.confirmed(.homeAssistant) == (delivered ? last : 0))
    }
}
