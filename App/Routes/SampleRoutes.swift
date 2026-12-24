import AppCore
import Foundation
import ScreenData
import WatchLink

/// Made-up routes, for looking around and for pictures: the made-up week's long hike, and its first part there and
/// back. The shelf and the model are the real ones; the watch is not.
enum SampleRoutes {
    /// `held`: a route stops at that share on its way, for a picture.
    @MainActor
    static func model(_ pages: Pages, _ state: SampleWatch.State, held: Double? = nil) async -> RoutesModel {
        let folder = URL.temporaryDirectory.appending(path: "sample-routes", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        let shelf = RouteShelf(folder: folder)
        if let route = await hike(pages) {
            let half = route.points.prefix(route.points.count * 2 / 5)
            let short = Route(name: "Walnut Creek, short way", sport: route.sport, points: half + half.reversed())
            _ = try? await shelf.add(short)
            _ = try? await shelf.add(route)
        }
        let link = SampleRouteLink(isAway: state == .away, held: held)
        let model = RoutesModel(shelf: shelf, link: link, files: WatchKind.all.compactMap(\.routes).first) { _, _ in }
        link.model = model
        model.meet(serial: "sample")
        await model.reload()
        if held != nil, let first = model.routes?.first { model.send(first.id) }
        return model
    }

    @concurrent
    private static func hike(_ pages: Pages) async -> Route? {
        guard let row = try? pages.activities(limit: 40).first(where: { $0.doing == .hiking }),
              let activity = try? pages.recording(ofActivity: row.id) else { return nil }
        let track = activity.track
        let points = (0..<track.count).compactMap { i -> Route.Point? in
            guard let latitude = track.latitude(at: i), let longitude = track.longitude(at: i) else { return nil }
            return Route.Point(latitude: latitude, longitude: longitude, height: track.altitude(at: i))
        }
        return points.count > 1 ? Route(name: row.name ?? "Route", sport: .hiking, points: points) : nil
    }
}

@MainActor
private final class SampleRouteLink: RoutesLink {
    weak var model: RoutesModel?
    private let isAway: Bool
    private let held: Double?
    private var sends: [String: Task<Void, Never>] = [:]

    init(isAway: Bool, held: Double?) {
        (self.isAway, self.held) = (isAway, held)
    }

    func sendRoute(_ file: RouteFile) async -> Bool {
        guard !isAway else { return false }
        sends[file.id] = Task { await arrive(file.id) }
        return true
    }

    func cancelRoute(id: String) async {
        sends.removeValue(forKey: id)?.cancel()
    }

    private func arrive(_ id: String) async {
        if let held {
            model?.heard(.sending(id: id, held))
            return
        }
        for step in 0...8 {
            model?.heard(.sending(id: id, Double(step) / 8))
            guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
        }
        model?.heard(.sent(id: id))
    }
}
