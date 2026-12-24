import AppSources
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The web, and a folder for what came from it: the same test need not ask for it twice. A file `offline` in the folder
/// pulls the plug; WEB_LAG in the environment is how many seconds every answer takes.
struct KeptWeb: Web {
    let folder: URL
    private let web: any Web
    private let lag = ProcessInfo.processInfo.environment["WEB_LAG"].flatMap { Double($0) } ?? 0

    init(folder: URL) {
        self.folder = folder
        let settings = URLSessionConfiguration.ephemeral
        settings.httpAdditionalHeaders = ["User-Agent": "Outland-tests/1 (offline maps for a watch)"]
        web = URLSessionWeb(session: URLSession(configuration: settings))
    }

    func content(of url: URL) async throws -> Data {
        if FileManager.default.fileExists(atPath: folder.appending(path: "offline").path) { throw URLError(.notConnectedToInternet) }
        try await Task.sleep(for: .seconds(lag))
        let place = folder.appending(path: (url.host ?? "") + url.path.replacingOccurrences(of: "/", with: "_"))
        if let kept = try? Data(contentsOf: place) { return kept }
        let content = try await web.content(of: url)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try content.write(to: place)
        return content
    }

    func file(from url: URL, progress: @escaping @Sendable (Int) -> Void) async throws -> URL {
        try await web.file(from: url, progress: progress)
    }
}

/// No web at all.
struct NoWeb: Web {
    func content(of url: URL) async throws -> Data { throw URLError(.notConnectedToInternet) }

    func file(from url: URL, progress: @escaping @Sendable (Int) -> Void) async throws -> URL {
        throw URLError(.notConnectedToInternet)
    }
}
