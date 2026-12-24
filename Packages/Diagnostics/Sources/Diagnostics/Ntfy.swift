import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking  // Linux
#endif

/// Where the logs go: an ntfy server, a topic on it and, for a server that is not open to everyone, an access token.
public struct NtfyConfig: Equatable, Sendable {
    public let server: URL
    public let topic: String
    public let token: String?

    public enum Problem: Error, Equatable, Sendable {
        /// The server is not a plain web address.
        case server
        /// Plain http to a host outside the home network.
        case plaintext
        /// ntfy's topics are 1 to 64 letters, digits, `-` and `_`.
        case topic
        case token
    }

    /// Takes what was typed or linked. A server without a scheme is an https one, and it may sit on a path. An empty
    /// token is one for a server that asks for none.
    public static func parse(server: String, topic: String, token: String = "") -> Result<NtfyConfig, Problem> {
        var text = server.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, !text.contains("://") { text = "https://" + text }
        while text.hasSuffix("/") { text.removeLast() }
        guard let parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let host = parts.host, !host.isEmpty, !host.contains(" "),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil, let url = parts.url
        else { return .failure(.server) }
        if scheme == "http", !isAtHome(host) { return .failure(.plaintext) }
        let topic = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...64).contains(topic.count),
              topic.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        else { return .failure(.topic) }
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard token.count <= 512, token.allSatisfy({ $0.isASCII && !$0.isWhitespace }) else { return .failure(.token) }
        return .success(NtfyConfig(server: url, topic: topic, token: token.isEmpty ? nil : token))
    }

    /// Private, link-local and carrier-grade NAT addresses, `.local` names and names of one word.
    static func isAtHome(_ host: String) -> Bool {
        let host = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if host.contains(":") {
            return host == "::1" || host.hasPrefix("fe80:") || host.hasPrefix("fc") || host.hasPrefix("fd")
        }
        if !host.contains(".") || host.hasSuffix(".local") { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let octets = parts.compactMap { UInt8($0) }
        guard parts.count == 4, octets.count == 4 else { return false }
        return switch (octets[0], octets[1]) {
        case (10, _), (127, _), (192, 168), (169, 254), (172, 16...31), (100, 64...127): true
        default: false
        }
    }

    /// A message of up to `LogQueue.messageLimit` bytes: the text is the body.
    public func post(title: String, text: String, priority: Int, tags: String? = nil) -> (URLRequest, body: Data) {
        var request = request("POST", query: [("title", title)], priority: priority, timeout: 15)
        request.setValue("text/plain; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if let tags { request.setValue(tags, forHTTPHeaderField: "Tags") }
        return (request, Data(text.utf8))
    }

    /// A file as an attachment: the body is the file, so title, text and name go into the address.
    public func put(title: String, text: String, file name: String, priority: Int) -> URLRequest {
        request("PUT", query: [("title", title), ("message", text), ("filename", name)], priority: priority,
                timeout: 90)
    }

    private func request(_ method: String, query: [(String, String)], priority: Int,
                         timeout: TimeInterval) -> URLRequest {
        var parts = URLComponents(url: server, resolvingAgainstBaseURL: false) ?? URLComponents()
        parts.percentEncodedPath += "/" + topic
        // Encoded strictly: a `+` or `&` has to survive the server's form decoding.
        var plain = CharacterSet()
        plain.insert(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        parts.percentEncodedQueryItems = query.map {
            URLQueryItem(name: $0, value: $1.addingPercentEncoding(withAllowedCharacters: plain))
        }
        var request = URLRequest(url: parts.url ?? server)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue(String(priority), forHTTPHeaderField: "Priority")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return request
    }
}

/// What a server's answer means for the sender.
public enum NtfyAnswer: Equatable, Sendable {
    case accepted
    /// 401: the server wants an access token.
    case needsToken
    /// 403: nothing may be written there.
    case refused
    /// 413, or a 400: the server will never take this message as it is.
    case tooLarge
    /// 429, 5xx and anything else: worth another try later.
    case later(status: Int)

    public init(status: Int) {
        self = switch status {
        case 200..<300: .accepted
        case 401: .needsToken
        case 403: .refused
        case 400, 413: .tooLarge
        default: .later(status: status)
        }
    }
}
