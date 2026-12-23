import Foundation
import WatchLink

/// What becomes of a Get or an Update. The way from the source to the watch counts as one.
public enum AppProgress: Equatable, Sendable {
    /// The share that is done, 0 to 1. It never falls.
    case moving(Double)
    /// Downloaded, and goes to the watch by itself when it is in reach.
    case waitingForWatch
    case installed
    case failed(AppFailure)
}

public enum AppFailure: Equatable, Sendable {
    case source(SourceError)
    /// The file is no app, or another one than it should be.
    case wrongFile
    case watch(InstallFailure)
}

/// The radio's side: what the shop needs from the link.
public protocol AppHands: Sendable {
    /// False when no watch is there.
    func install(_ app: AppPackage) async -> Bool
    func cancelInstall(id: String) async
}

/// The sources, and the apps on their way from there to the watch. One instance per app.
///
/// Tell it what the link reports: `heard` for every `WatchEvent.apps`, `watchIsReady` when a conversation is ready. A
/// lost link costs nothing: what did not arrive goes again, also after the app was closed.
public actor AppShop {
    /// Reads who an app's file says it is, for the brand of the watch. Nil for a file that is no app.
    public typealias Reader = @Sendable ([UInt8]) -> (id: String, kind: WatchApp.Kind)?

    private struct Memory: Codable {
        var sources: [AppSource] = []
        /// Downloaded for the watch and not there yet.
        var waiting: [String] = []
    }

    /// Of the whole way, how much is the download. Bluetooth is the slow part.
    private static let downloadShare = 0.2

    private let folder: URL
    private let web: any Web
    private let hands: any AppHands
    private let read: Reader
    private var memory: Memory
    private var jobs: [String: AppProgress] = [:]
    private var downloads: [String: Task<Void, Never>] = [:]
    private var listeners: [UUID: AsyncStream<Void>.Continuation] = [:]

    public init(folder: URL, web: any Web = URLSessionWeb(), hands: any AppHands, read: @escaping Reader) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        (self.folder, self.web, self.hands, self.read) = (folder, web, hands, read)
        memory = (try? Data(contentsOf: folder.appending(path: "shop.json")))
            .flatMap { try? JSONDecoder().decode(Memory.self, from: $0) } ?? Memory()
        for id in memory.waiting { jobs[id] = .waitingForWatch }
    }

    // MARK: Sources

    public var sources: [AppSource] { memory.sources }

    /// Takes a link as people paste it: to the list, or to the page of the repository that holds it. The same source
    /// twice is there once.
    @discardableResult
    public func add(_ link: String) async throws -> AppSource {
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text.contains("://") ? text : "https://" + text), let host = url.host(), !host.isEmpty,
              ["https", "http"].contains(url.scheme?.lowercased()) else { throw SourceError.badLink }
        var source = try await find(url)
        if let index = memory.sources.firstIndex(where: { $0.address == source.address }) {
            source.isAutomatic = memory.sources[index].isAutomatic
            memory.sources[index] = source
        } else {
            memory.sources.append(source)
        }
        changed()
        return source
    }

    public func remove(_ source: URL) {
        memory.sources.removeAll { $0.address == source }
        changed()
    }

    public func set(_ source: URL, isAutomatic: Bool) {
        guard let index = memory.sources.firstIndex(where: { $0.address == source }) else { return }
        memory.sources[index].isAutomatic = isAutomatic
        changed()
    }

    /// Reads every list again. One that does not answer stays as it was, and the result is false.
    @discardableResult
    public func refresh() async -> Bool {
        var isRead = true
        for address in memory.sources.map(\.address) {
            guard var source = try? await fetch(address) else {
                isRead = false
                continue
            }
            guard let index = memory.sources.firstIndex(where: { $0.address == address }) else { continue }
            source.isAutomatic = memory.sources[index].isAutomatic
            memory.sources[index] = source
        }
        changed()
        return isRead
    }

    private func find(_ url: URL) async throws -> AppSource {
        do {
            return try await fetch(url)
        } catch SourceError.notASource {
            for place in Self.places(in: url) {
                if let source = try? await fetch(place) { return source }
            }
            throw SourceError.notASource
        }
    }

    /// Where the list is when `page` only shows its folder or repository.
    private static func places(in page: URL) -> [URL] {
        let path = page.pathComponents.filter { $0 != "/" }
        guard var parts = URLComponents(url: page, resolvingAgainstBaseURL: true) else { return [] }
        (parts.query, parts.fragment) = (nil, nil)
        var places = parts.url.map { [$0.appending(path: "list.json")] } ?? []
        if path.count == 2 {
            let isGitHub = parts.host?.lowercased() == "github.com"
            if isGitHub { parts.host = "raw.githubusercontent.com" }
            parts.path = "/" + (path + (isGitHub ? ["HEAD"] : ["raw", "branch", "HEAD"]) + ["list.json"]).joined(separator: "/")
            if let place = parts.url { places.insert(place, at: 0) }
        }
        return places
    }

    private func fetch(_ url: URL) async throws -> AppSource {
        guard let data = try? await web.content(of: url) else { throw SourceError.unreachable }
        return try AppSource(data, from: url)
    }

    // MARK: Apps

    /// Newer versions of what is on the watch.
    public func updates(for apps: [WatchApp], on watch: Int?) -> [OfferedApp] {
        memory.sources.flatMap(\.apps).filter { offer in
            guard let app = apps.first(where: { $0.id == offer.id }), let newest = offer.newest(for: watch) else { return false }
            return offer.version(of: app, on: watch) != newest.version
        }
    }

    /// Fetches the updates from sources that are set to do so by themselves.
    public func updateByItself(_ apps: [WatchApp], on watch: Int?) {
        let automatic = Set(memory.sources.filter(\.isAutomatic).flatMap(\.apps).map(\.id))
        for app in updates(for: apps, on: watch) where automatic.contains(app.id) && jobs[app.id] == nil {
            get(app, for: watch)
        }
    }

    /// What is on its way, and what came of it since the app was opened.
    public var progress: [String: AppProgress] { jobs }

    /// Get or Update: downloads the newest version for this watch and puts it there.
    public func get(_ app: OfferedApp, for watch: Int?) {
        guard downloads[app.id] == nil, let file = app.newest(for: watch)?.file else { return }
        forget(app.id)
        set(app.id, .moving(0))
        downloads[app.id] = Task { await self.fetch(file, for: app.id) }
    }

    /// The cross on the button. Too late once the whole file is on the watch.
    public func cancel(_ id: String) async {
        if let download = downloads.removeValue(forKey: id) { download.cancel() }
        if memory.waiting.contains(id) {
            forget(id)
            await hands.cancelInstall(id: id)
        }
        jobs[id] = nil
        changed()
    }

    private func fetch(_ file: RemoteFile, for id: String) async {
        do {
            let arrived = try await file.download(over: web) { share in
                Task { await self.downloaded(id, share) }
            }
            defer { try? FileManager.default.removeItem(at: arrived) }
            let bytes = [UInt8](try Data(contentsOf: arrived))
            guard downloads[id] != nil, !Task.isCancelled else { return }
            downloads[id] = nil
            guard let app = read(bytes), app.id == id else { return set(id, .failed(.wrongFile)) }
            try Data(bytes).write(to: place(of: id), options: .atomic)
            memory.waiting.append(id)
            await send(id)
        } catch is CancellationError {
        } catch {
            guard downloads.removeValue(forKey: id) != nil else { return }
            set(id, .failed(.source(error as? SourceError ?? .damaged)))
        }
    }

    /// Word of a download that is over comes too late.
    private func downloaded(_ id: String, _ share: Double) {
        if downloads[id] != nil { move(id, to: share * Self.downloadShare) }
    }

    // MARK: The way to the watch

    /// A conversation with the watch has started: what waits goes now.
    public func watchIsReady() async {
        for id in memory.waiting { await send(id) }
    }

    public func heard(_ event: AppsEvent) {
        switch event {
        case .sending(let id, let share) where memory.waiting.contains(id):
            move(id, to: Self.downloadShare + share * (1 - Self.downloadShare))
        case .installed(let id) where memory.waiting.contains(id):
            forget(id)
            set(id, .installed)
        case .failed(let id, .interrupted) where memory.waiting.contains(id):
            set(id, .waitingForWatch)
        case .failed(let id, let failure) where memory.waiting.contains(id):
            forget(id)
            set(id, .failed(.watch(failure)))
        default:
            break
        }
    }

    private func send(_ id: String) async {
        guard let data = try? Data(contentsOf: place(of: id)) else {
            forget(id)
            return set(id, .failed(.source(.damaged)))
        }
        let isTaken = await hands.install(AppPackage(id: id, bytes: [UInt8](data)))
        if !isTaken, memory.waiting.contains(id) { set(id, .waitingForWatch) } else { changed() }
    }

    // MARK: Inside

    /// Something is different: read again.
    public func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        listeners[id] = continuation
        continuation.onTermination = { _ in Task { await self.forgetListener(id) } }
        return stream
    }

    private func forgetListener(_ id: UUID) { listeners[id] = nil }

    /// Forward only: the bar never runs backwards, whatever arrives late or again.
    private func move(_ id: String, to share: Double) {
        switch jobs[id] {
        case .moving(let before): if share > before { set(id, .moving(share)) }
        case .waitingForWatch: set(id, .moving(max(share, Self.downloadShare)))
        default: break
        }
    }

    private func set(_ id: String, _ progress: AppProgress) {
        jobs[id] = progress
        changed()
    }

    private func forget(_ id: String) {
        memory.waiting.removeAll { $0 == id }
        try? FileManager.default.removeItem(at: place(of: id))
    }

    private func place(of id: String) -> URL { folder.appending(path: "\(id).app") }

    private func changed() {
        // Lost only if the disk is full; then the next launch shows an older state.
        try? JSONEncoder().encode(memory).write(to: folder.appending(path: "shop.json"), options: .atomic)
        for listener in listeners.values { listener.yield() }
    }
}
