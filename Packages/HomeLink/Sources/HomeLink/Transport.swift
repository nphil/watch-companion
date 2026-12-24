import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Carries a signed message to Home Assistant and brings back what it said. The app may give its own.
public protocol Transport: Sendable {
    func send(_ outgoing: Outgoing) async throws -> Answer
}

public struct URLSessionTransport: Transport {
    private let session: URLSession

    public init(session: URLSession = URLSession(configuration: .ephemeral)) {
        self.session = session
    }

    public func send(_ outgoing: Outgoing) async throws -> Answer {
        var request = URLRequest(url: outgoing.url)
        request.httpMethod = "POST"
        // Away from home the internal address answers nothing; do not wait long for it.
        request.timeoutInterval = outgoing.timeout ?? (outgoing.isInternal ? 10 : 30)
        for (name, value) in outgoing.headers { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = outgoing.body
        let (body, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        var headers: [String: String] = [:]
        for case let (name as String, value as String) in response.allHeaderFields { headers[name] = value }
        return Answer(status: response.statusCode, headers: headers, body: body)
    }
}
