import Foundation
import WatchLink

/// A route as the list shows it, kept beside the whole line.
public struct SavedRoute: Shelved {
    public static let listName = "routes"
    public static let fileEndings = ["route", "file"]

    public var id: String
    public var name: String
    /// Metres.
    public var distance: Double
    public var ascent: Double?
    /// A few points of the line, for its small picture.
    public var line: [Route.Point]
    /// The trail it was found as, and which way it is walked: `TrailWalk.key`. Nil for one that came otherwise.
    public var trail: String?
    public var isWanted = false
    public var sentTo: String?
    public var failure: ShelfFailure?
}

/// The routes: each line in a file of its own, and beside it the file it came in where a watch takes that as it is.
extension Shelf where Item == SavedRoute {
    /// `file` is the watch's own file the route was read from.
    @discardableResult
    public func add(_ route: Route, file: [UInt8]? = nil, trail: String? = nil) throws -> SavedRoute {
        let saved = SavedRoute(id: UUID().uuidString, name: route.name, distance: route.distances().last ?? 0,
                               ascent: RouteShape(route).profile?.up, line: route.points.sampled(most: 80), trail: trail)
        try write(route, saved.id)
        if let file { try Data(file).write(to: original(saved.id), options: .atomic) }
        insert(saved)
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

    private func line(_ id: String) -> URL { folder.appending(path: "\(id).route") }
    private func original(_ id: String) -> URL { folder.appending(path: "\(id).file") }

    private func write(_ route: Route, _ id: String) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(route).write(to: line(id), options: .atomic)
    }
}

extension Array {
    /// Every so many of them, with both ends.
    public func sampled(most: Int) -> [Element] {
        guard count > most, most > 1 else { return self }
        return (0..<most).map { self[$0 * (count - 1) / (most - 1)] }
    }
}
