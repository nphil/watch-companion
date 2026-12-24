import Foundation

/// The watch, or an app on it, wants something from the web and asks the phone to fetch it. Answer every one with
/// `WatchConversation.answerWeb`. An app's requests come out only for `LinkOptions.webHosts`, the watch's own only with
/// `LinkOptions.hasInternet`; the rest is refused.
public struct WebRequest: Equatable, Sendable {
    public enum Method: String, Sendable {
        case get = "GET", put = "PUT", post = "POST", delete = "DELETE", patch = "PATCH", head = "HEAD"
    }

    /// The only form in which the app can take the answer.
    public enum Format: Sendable {
        case object, form, text, xml
        /// The bytes as they come. The watch asks for itself: pass the request on as it is.
        case raw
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
    /// The watch says that the content of the answer may come packed. Not which way.
    public var takesPacked: Bool

    public init(id: Int, method: Method = .get, address: String, headers: [String: String] = [:], body: [UInt8] = [],
                format: Format = .text, maxBytes: Int? = nil, takesPacked: Bool = false) {
        self.id = id
        self.method = method
        self.address = address
        self.headers = headers
        self.body = body
        self.format = format
        self.maxBytes = maxBytes
        self.takesPacked = takesPacked
    }

    public var host: String? { URLComponents(string: address)?.host?.lowercased() }
}

/// Ways to pack the content of an answer: both wrappers of the same thing, and one that says it needs little memory.
public enum Packing: String, CaseIterable, Codable, Sendable {
    case zlib, gzip, smallZlib
}

public enum WebAnswer: Equatable, Sendable {
    /// Content for an app that asked for `Format.text`.
    case text(String)
    /// The same, smaller on its way. Only for a request that `takesPacked`, and which way the watch reads is not known.
    case packed(String, Packing)
    /// What the web said to a request for `Format.raw`, with the headers the watch may care about.
    case content([UInt8], status: Int = 200, headers: [String: String] = [:])
    /// No content, only the web's number for what went wrong, for example 404.
    case status(Int)
    /// Nobody answered in time.
    case unreachable
}
