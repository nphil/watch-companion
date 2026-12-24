import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Fetches from the web. The app may give its own.
public protocol Web: Sendable {
    /// Throws unless the address answered with content.
    func content(of url: URL) async throws -> Data
    /// Puts the content into a new file. `progress` hears how many bytes arrived.
    func file(from url: URL, progress: @escaping @Sendable (Int) -> Void) async throws -> URL
}

/// A file on offer somewhere, and how to know that it arrived as it was meant.
public struct RemoteFile: Codable, Equatable, Sendable {
    public var url: URL
    public var bytes: Int
    /// 64 hex digits.
    public var sha256: String

    public init(url: URL, bytes: Int, sha256: String) {
        self.url = url
        self.bytes = bytes
        self.sha256 = sha256
    }

    /// Downloads it into a file of its own, which now belongs to the caller. `progress` gets a share that never falls.
    public func download(over web: any Web, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        let file: URL
        do {
            file = try await web.file(from: url) { [bytes] in progress(min(1, Double($0) / Double(max(1, bytes)))) }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw SourceError.unreachable
        }
        guard (try? Self.sha256(of: file)) == sha256.lowercased() else {
            try? FileManager.default.removeItem(at: file)
            throw SourceError.damaged
        }
        return file
    }

    private static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let part = try handle.read(upToCount: 1 << 20), !part.isEmpty { hash.update(data: part) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// The one way to a SHA-256 that every system has.
public enum SHA256Sum {
    public static func of(_ data: Data) -> [UInt8] { Array(SHA256.hash(data: data)) }
}

public enum SourceError: Error, Equatable, Sendable {
    /// Not a web address.
    case badLink
    case unreachable
    /// Something answers there, but it is no source.
    case notASource
    /// Made for a newer version of the app.
    case tooNew
    /// The file is not the one the source announced.
    case damaged
}

public struct URLSessionWeb: Web {
    private let session: URLSession

    public init(session: URLSession = URLSession(configuration: .ephemeral)) {
        self.session = session
    }

    public func content(of url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20  // a list is small, and someone is waiting
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    public func file(from url: URL, progress: @escaping @Sendable (Int) -> Void) async throws -> URL {
        #if canImport(ObjectiveC)
        let (file, response) = try await session.download(for: URLRequest(url: url), delegate: Watcher(progress))
        #else
        let (file, response) = try await session.download(for: URLRequest(url: url))
        #endif
        // The system deletes its own file soon after.
        let place = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.moveItem(at: file, to: place)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            try? FileManager.default.removeItem(at: place)
            throw URLError(.badServerResponse)
        }
        return place
    }

    #if canImport(ObjectiveC)
    /// The system does not tell a download made this way how far it is, so the task itself is watched.
    private final class Watcher: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private let progress: @Sendable (Int) -> Void
        /// Set once, before the task starts.
        private var watching: NSKeyValueObservation?

        init(_ progress: @escaping @Sendable (Int) -> Void) { self.progress = progress }

        func urlSession(_: URLSession, didCreateTask task: URLSessionTask) {
            watching = task.observe(\.countOfBytesReceived) { [progress] task, _ in progress(Int(task.countOfBytesReceived)) }
        }
    }
    #endif
}
