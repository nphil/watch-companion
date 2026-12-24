import Diagnostics
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking  // Linux
#endif

/// Uploads to the log server. No cookies, no cache, and no waiting for a connection: what cannot go stays in the queue.
enum NtfyClient {
    struct Outcome: Sendable {
        /// Nil when nothing answered.
        var answer: NtfyAnswer?
        /// The seconds the server asks to be left alone.
        var retryAfter: Double?
    }

    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.httpShouldSetCookies = false
        settings.urlCache = nil
        settings.timeoutIntervalForResource = 180
        return URLSession(configuration: settings)
    }()

    static func send(_ request: URLRequest, body: Data) async -> Outcome {
        outcome(try? await session.upload(for: request, from: body))
    }

    static func send(_ request: URLRequest, file: URL) async -> Outcome {
        outcome(try? await session.upload(for: request, fromFile: file))
    }

    private static func outcome(_ result: (Data, URLResponse)?) -> Outcome {
        guard let response = result?.1 as? HTTPURLResponse else { return Outcome() }
        return Outcome(answer: NtfyAnswer(status: response.statusCode),
                       retryAfter: response.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init))
    }
}
