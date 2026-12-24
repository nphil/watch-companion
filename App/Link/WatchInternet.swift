import Diagnostics
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking  // Linux
#endif
import WatchLink

/// Fetches what the watch itself wants from the web, exactly as it asked, and brings the answer back unread.
enum WatchInternet {
    /// The phone writes these itself.
    private static let ours: Set<String> = ["host", "connection", "content-length", "accept-encoding", "transfer-encoding"]
    /// What the watch may care about in the answer.
    private static let kept = ["Content-Type", "ETag", "Cache-Control", "Last-Modified", "Expires"]
    /// The watch's requests carry its own sign-in: no cookies, nothing kept.
    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        settings.httpShouldSetCookies = false
        settings.urlCache = nil
        settings.timeoutIntervalForRequest = 15
        settings.timeoutIntervalForResource = 25
        return URLSession(configuration: settings)
    }()

    static func fetch(_ request: WebRequest) async -> WebAnswer {
        guard let url = URL(string: request.address), url.scheme == "https" else { return .status(400) }
        var ask = URLRequest(url: url)
        ask.httpMethod = request.method.rawValue
        for (name, value) in request.headers where !ours.contains(name.lowercased()) {
            ask.setValue(value, forHTTPHeaderField: name)
        }
        if !request.body.isEmpty { ask.httpBody = Data(request.body) }
        guard let (data, response) = try? await session.data(for: ask), let web = response as? HTTPURLResponse
        else { return .unreachable }
        let headers = kept.reduce(into: [String: String]()) { $0[$1] = web.value(forHTTPHeaderField: $1) }
        return .content([UInt8](data), status: web.statusCode, headers: headers)
    }

    /// How much to make of it in the journal.
    static func level(_ answer: WebAnswer) -> LogLevel {
        switch answer {
        case .content(_, let status, _), .status(let status): status < 400 ? .normal : .problem
        default: .problem
        }
    }

    /// For the journal: the path, which holds no position, and what came of it.
    static func words(_ request: WebRequest, _ answer: WebAnswer) -> String {
        let path = URLComponents(string: request.address)?.path ?? ""
        return switch answer {
        case .content(let bytes, let status, _): "Internet: \(path) \(status), \(bytes.count) bytes"
        case .status(let code): "Internet: \(path) \(code)"
        default: "Internet: \(path) not reached"
        }
    }
}
