import Foundation

/// An app on the watch wants something from the web and asks the phone to fetch it. Answer every one with
/// `WatchConversation.answerWeb`. Only requests for `LinkOptions.webHosts` come out; the rest is refused.
public struct WebRequest: Equatable, Sendable {
    public enum Method: String, Sendable {
        case get = "GET", put = "PUT", post = "POST", delete = "DELETE", patch = "PATCH", head = "HEAD"
    }

    /// The only form in which the app can take the answer.
    public enum Format: Sendable {
        case object, form, text, xml
    }

    /// The brand's own, to answer this request.
    public var id: Int
    public var method: Method
    /// It can hold a position: never write it into the journal.
    public var address: String
    public var headers: [String: String]
    /// As the watch sent it.
    public var body: [UInt8]
    public var format: Format
    /// The most bytes the content of the answer may have, where the watch says so.
    public var maxBytes: Int?

    public init(id: Int, method: Method = .get, address: String, headers: [String: String] = [:], body: [UInt8] = [],
                format: Format = .text, maxBytes: Int? = nil) {
        self.id = id
        self.method = method
        self.address = address
        self.headers = headers
        self.body = body
        self.format = format
        self.maxBytes = maxBytes
    }

    public var host: String? { URLComponents(string: address)?.host?.lowercased() }
}

public enum WebAnswer: Equatable, Sendable {
    /// Content for an app that asked for `Format.text`.
    case text(String)
    /// No content, only the web's number for what went wrong, for example 404.
    case status(Int)
    /// Nobody answered in time.
    case unreachable
}
