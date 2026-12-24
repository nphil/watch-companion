import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import Diagnostics

struct NtfyTests {
    @Test(arguments: [
        ("https://ntfy.example.org/", "https://ntfy.example.org"),
        (" ntfy.example.org ", "https://ntfy.example.org"),
        ("https://example.org/ntfy", "https://example.org/ntfy"),
        ("http://192.168.1.10:8080", "http://192.168.1.10:8080"),
        ("http://100.80.1.2", "http://100.80.1.2"),
        ("http://box.local", "http://box.local"),
    ])
    func takesServers(typed: String, server: String) throws {
        #expect(try NtfyConfig.parse(server: typed, topic: "phone-logs").get().server.absoluteString == server)
    }

    @Test(arguments: [
        ("http://ntfy.example.org", "logs", NtfyConfig.Problem.plaintext),
        ("http://172.32.0.1", "logs", .plaintext),
        ("ftp://example.org", "logs", .server),
        ("https://user:pass@example.org", "logs", .server),
        ("https://example.org?x=1", "logs", .server),
        ("", "logs", .server),
        ("example.org", "", .topic),
        ("example.org", "a/b", .topic),
        ("example.org", String(repeating: "a", count: 65), .topic),
    ])
    func refusesWhatCannotBe(server: String, topic: String, problem: NtfyConfig.Problem) {
        #expect(NtfyConfig.parse(server: server, topic: topic) == .failure(problem))
    }

    @Test func buildsRequests() throws {
        let config = try NtfyConfig.parse(server: "example.org/base", topic: "logs", token: "tk_secret").get()
        let (post, body) = config.post(title: "App 1, iPhone 17 Pro", text: "hi", priority: 3, tags: "warning")
        #expect(post.url?.absoluteString == "https://example.org/base/logs?title=App%201%2C%20iPhone%2017%20Pro")
        #expect(post.value(forHTTPHeaderField: "Authorization") == "Bearer tk_secret")
        #expect(post.value(forHTTPHeaderField: "Priority") == "3")
        #expect(body == Data("hi".utf8))
        let put = config.put(title: "a+b", text: "x&y", file: "journal.txt", priority: 2)
        #expect(put.httpMethod == "PUT")
        #expect(put.url?.query(percentEncoded: true) == "title=a%2Bb&message=x%26y&filename=journal.txt")
    }

    @Test func readsAnswers() {
        #expect([200, 401, 403, 413, 429, 503].map(NtfyAnswer.init) == [
            .accepted, .needsToken, .refused, .tooLarge, .later(status: 429), .later(status: 503),
        ])
    }
}
