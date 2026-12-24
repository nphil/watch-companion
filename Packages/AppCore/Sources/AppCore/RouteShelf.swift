import Foundation
import WatchLink

/// A route as the list shows it, kept beside the whole line.
public struct SavedRoute: Codable, Equatable, Identifiable, Sendable {
    public enum Failure: String, Codable, Sendable { case refused, silent }

    public var id: String
    public var name: String
    /// Metres.
    public var distance: Double
    public var ascent: Double?
    /// A few points of the line, for its small picture.
    public var line: [Route.Point]
    /// It goes to the watch as soon as one is there.
    public var isWanted = false
    /// The watch that has it.
    public var sentTo: String?
    public var failure: Failure?
}

/// The routes on this iPhone, newest first: a list of them, each line in a file of its own, and beside it the file it
/// came in where a watch takes that as it is.
public actor RouteShelf {
    public private(set) var routes: [SavedRoute]
    private let folder: URL

    public init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let kept = try? Data(contentsOf: folder.appending(path: "routes.json"))
        routes = kept.flatMap { try? JSONDecoder().decode([SavedRoute].self, from: $0) } ?? []
    }

    /// `file` is the watch's own file the route was read from.
    @discardableResult
    public func add(_ route: Route, file: [UInt8]? = nil) throws -> SavedRoute {
        let saved = SavedRoute(id: UUID().uuidString, name: route.name, distance: route.distances().last ?? 0,
                               ascent: route.ascent(), line: Self.sample(route.points, most: 80))
        try write(route, saved.id)
        if let file { try Data(file).write(to: original(saved.id), options: .atomic) }
        routes.insert(saved, at: 0)
        keep()
        return saved
    }

    public func route(_ id: String) -> Route? {
        (try? Data(contentsOf: line(id))).flatMap { try? PropertyListDecoder().decode(Route.self, from: $0) }
    }

    /// The file it came in, while it still says what the route says.
    public func file(_ id: String) -> [UInt8]? {
        (try? Data(contentsOf: original(id))).map { [UInt8]($0) }
    }

    /// The file it came in has the old name, and the watch too: it is made anew and can go again.
    public func rename(_ id: String, to name: String) {
        guard var route = route(id), route.name != name, !name.isEmpty else { return }
        route.name = name
        guard (try? write(route, id)) != nil else { return }
        try? FileManager.default.removeItem(at: original(id))
        change(id) { ($0.name, $0.sentTo, $0.failure) = (name, nil, nil) }
    }

    public func remove(_ id: String) {
        routes.removeAll { $0.id == id }
        try? FileManager.default.removeItem(at: line(id))
        try? FileManager.default.removeItem(at: original(id))
        keep()
    }

    public func want(_ id: String, _ isWanted: Bool) {
        change(id) { ($0.isWanted, $0.failure) = (isWanted, nil) }
    }

    /// What the link said about one that was on its way to the watch with serial `serial`. A lost link changes
    /// nothing: it still waits.
    public func heard(_ event: RouteEvent, on serial: String) {
        switch event {
        case .sent(let id): change(id) { ($0.isWanted, $0.sentTo, $0.failure) = (false, serial, nil) }
        case .failed(let id, .refused): change(id) { ($0.isWanted, $0.failure) = (false, .refused) }
        case .failed(let id, .silent): change(id) { ($0.isWanted, $0.failure) = (false, .silent) }
        case .failed(_, .interrupted), .sending: break
        }
    }

    /// Every so many points, with both ends.
    public static func sample<Element>(_ points: [Element], most: Int) -> [Element] {
        guard points.count > most, most > 1 else { return points }
        return (0..<most).map { points[$0 * (points.count - 1) / (most - 1)] }
    }

    private func line(_ id: String) -> URL { folder.appending(path: "\(id).route") }
    private func original(_ id: String) -> URL { folder.appending(path: "\(id).file") }

    private func write(_ route: Route, _ id: String) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(route).write(to: line(id), options: .atomic)
    }

    private func change(_ id: String, _ body: (inout SavedRoute) -> Void) {
        guard let i = routes.firstIndex(where: { $0.id == id }) else { return }
        body(&routes[i])
        keep()
    }

    private func keep() {
        try? JSONEncoder().encode(routes).write(to: folder.appending(path: "routes.json"), options: .atomic)
    }
}
