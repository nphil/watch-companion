import AppCore
import AppSources
import Foundation
import Observation
import Outland
import WatchLink

/// Routes on the map of Outland on the watch, each with the maps of the land it runs through. They are the library's:
/// one that is deleted there goes here, too, and one with a new name goes again.
@MainActor
@Observable
final class MapRoutes {
    /// Getting the maps along a route.
    enum Job: Equatable {
        case making(Double)
        case failed(AroundFailure)
    }

    /// Those meant for the watch.
    private(set) var routes: [ShelfRoute] = []
    /// On their way onto the shelf: their turns are looked for, which takes a moment.
    private(set) var adding: Set<String> = []
    private(set) var jobs: [String: Job] = [:]

    @ObservationIgnored private let apps: AppsModel
    @ObservationIgnored private let library: ShelfModel<SavedRoute>
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    /// Maps are made one after the other: asking for another one stops the one before.
    @ObservationIgnored private var last: Task<Void, Never>?
    /// The ways of the routes looked at, thinned to what finding their maps needs.
    @ObservationIgnored private var ways: [String: Route] = [:]

    /// So many maps at one touch, about 100 km of way: the watch has no room for many more.
    private static let mostMaps = 6

    init(apps: AppsModel, library: ShelfModel<SavedRoute>) {
        (self.apps, self.library) = (apps, library)
        guard let shelf = apps.shelf else { return }
        routes = shelf.routes
        let events = shelf.events()
        Task { [weak self] in
            for await event in events where event == .changed { self?.routes = shelf.routes }
        }
        let changes = Observations { library.items }
        Task { [weak self] in
            for await items in changes {
                if let items { await self?.follow(items, shelf) }
            }
        }
    }

    /// Outland, when the watch has it: its map is where a route goes.
    var app: ListedApp? {
        guard apps.shelf != nil, let app = apps.app(for: AppsModel.outland), app.onWatch != nil else { return nil }
        return app
    }

    /// Outland on the watch says it is too old for routes.
    var isAppTooOld: Bool { apps.shelf?.takesRoutes == false }

    func route(_ id: String) -> ShelfRoute? { routes.first { $0.id == id } }
    func isOnWatch(_ id: String) -> Bool { route(id)?.state == .onWatch && app != nil }

    /// The maps along a route of the library. Nil when there are none to speak of.
    func land(_ id: String) async -> RouteLand? {
        guard let around = apps.around, let way = await way(id) else { return nil }
        return await around.land(way)
    }

    // MARK: What the screens do

    /// Puts a route onto Outland's map, with the maps along it. Outland opens on the watch to take them.
    func add(_ id: String, isWatchThere: Bool) {
        guard let shelf = apps.shelf, adding.insert(id).inserted else { return }
        let until = Date.now + AppsModel.wishLasts
        Task {
            let route = await library.line(id)
            if let route, adding.contains(id) { await shelf.addRoute(route, id: id) }
            // Stopped meanwhile.
            guard adding.remove(id) != nil else { return }
            routes = shelf.routes
            guard let route, self.route(id) != nil else { return library.answer = "Not saved" }
            apps.note("Outland: route added, \(route.points.count) points")
            getMaps(id)
            if isWatchThere { await open(until: until) }
        }
    }

    /// Off the watch. The route stays in the library, and the maps stay where they are.
    func remove(_ id: String) {
        adding.remove(id)
        ways[id] = nil
        stopMaps(id)
        apps.shelf?.removeRoute(id)
        routes = apps.shelf?.routes ?? []
    }

    /// Opens Outland on the watch, which takes what waits for it.
    func open() {
        Task { await open(until: Date.now + AppsModel.wishLasts) }
    }

    /// Puts the maps along a route on the watch, and makes those that are missing.
    func getMaps(_ id: String) {
        guard let around = apps.around, tasks[id] == nil else { return }
        jobs[id] = .making(0)
        let before = last
        let task = Task {
            await before?.value
            await withBackgroundTime("Maps along a route") { await self.makeMaps(id, around) }
        }
        (tasks[id], last) = (task, task)
    }

    func stopMaps(_ id: String) {
        tasks.removeValue(forKey: id)?.cancel()
        jobs[id] = nil
    }

    // MARK: Inside

    /// One that is too old for routes is brought up to date first, and opens after that.
    private func open(until: Date) async {
        if isAppTooOld {
            await apps.refresh(olderThan: 60)  // a newer one may be out since
            switch app?.button {
            case .update, .failed: if let app { return apps.get(app, isWatchThere: true) }
            default: break
            }
        }
        if let app { apps.fetch(app.id, until: until) }
    }

    private func makeMaps(_ id: String, _ around: MapAround) async {
        var failure: AroundFailure?
        if !Task.isCancelled, let land = await land(id) {
            // Taken off the watch, or without room there so far.
            if land.maps.contains(where: { $0.state == .onPhone }) { apps.shelf?.bringFirst(land.maps.map(\.id)) }
            let places = land.missing.prefix(Self.mostMaps)
            do {
                for (i, place) in places.enumerated() {
                    try await around.make(place.latitude, place.longitude) { share in
                        Task { @MainActor in self.made(id, (Double(i) + share) / Double(places.count)) }
                    }
                }
                if !places.isEmpty { apps.note("Outland: maps made along a route: \(places.count)") }
            } catch {
                failure = AroundFailure(error)
            }
        }
        // Stopped by the person: the job is gone already.
        guard !Task.isCancelled else { return }
        if let failure { apps.note("Outland: no map along a route, \(failure.reason)", .problem) }
        tasks[id] = nil
        jobs[id] = failure.map(Job.failed)
    }

    private func made(_ id: String, _ share: Double) {
        if case .making(let before) = jobs[id], share > before { jobs[id] = .making(share) }
    }

    private func way(_ id: String) async -> Route? {
        if let way = ways[id] { return way }
        guard let line = await library.line(id) else { return nil }
        let way = Route(name: "", points: line.points.sampled(most: 2000))
        ways[id] = way
        return way
    }

    private func follow(_ items: [SavedRoute], _ shelf: MapShelf) async {
        for route in shelf.routes {
            guard let kept = items.first(where: { $0.id == route.id }) else {
                remove(route.id)
                continue
            }
            if kept.name != route.name, let line = await library.line(kept.id) { await shelf.addRoute(line, id: kept.id) }
        }
    }
}
