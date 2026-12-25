import AppCore
import Diagnostics
import Foundation
import Trails
import WatchData
import WatchLink

extension ShelfModel where Item == SavedRoute {
    /// `files` is nil for a brand whose watches take no routes.
    convenience init(shelf: Shelf<SavedRoute>, link: any SendingLink, files: RouteFiles?,
                     note: @escaping (String, LogLevel) -> Void) {
        let make = files.map { files in
            { @Sendable (id: String) in await Self.make(id, from: shelf, files) }
        }
        self.init(.route, shelf: shelf, link: link, make: make, note: note)
    }

    @concurrent
    private static func make(_ id: String, from shelf: Shelf<SavedRoute>, _ files: RouteFiles) async -> MadeFile? {
        guard let route = await shelf.route(id) else { return nil }
        if let original = await shelf.file(id) {
            return MadeFile(bytes: original, holds: "\(route.points.count) points")
        }
        let made = files.write(route, .now)
        return MadeFile(bytes: made.bytes, holds: "\(made.points) points")
    }

    /// The whole line, for the route's page.
    func line(_ id: String) async -> Route? { await shelf.route(id) }

    /// `file` is the watch's own file the route was read from.
    func add(_ route: Route, file: [UInt8]? = nil) async {
        await show(added: try? await shelf.add(route, file: file).id)
    }

    /// A trail someone looks at: no page opens. `key`: which trail, and which way it is walked.
    func keep(_ route: Route, as key: String) async -> String? {
        guard let id = try? await shelf.add(route, trail: key).id else {
            answer = "Not saved"
            return nil
        }
        await reload()
        return id
    }

    func saved(as key: String) -> SavedRoute? { items?.first { $0.trail == key } }

    /// Whichever way it is walked.
    func isSaved(_ trail: Trail) -> Bool {
        items?.contains { $0.trail == trail.id || $0.trail?.hasPrefix("\(trail.id)|") == true } == true
    }

    /// The way of a recorded activity.
    func save(_ activity: Activity, named name: String) async {
        let route = await Self.route(of: activity, named: name)
        if route.points.count > 1 { await add(route) }
    }

    @concurrent
    private static func route(of activity: Activity, named name: String) async -> Route {
        let track = activity.track
        let points = (0..<track.count).compactMap { i -> Route.Point? in
            guard let latitude = track.latitude(at: i), let longitude = track.longitude(at: i) else { return nil }
            return Route.Point(latitude: latitude, longitude: longitude, height: track.altitude(at: i))
        }
        return Route(name: name, sport: activity.sessions.first?.sport ?? .generic, points: points)
    }

    func rename(_ id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, item(id)?.name != name else { return }
        change(id) { await $0.rename(id, to: name) }
    }
}
