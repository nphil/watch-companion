import AppCore
import Foundation
import ScreenData
import WatchLink

/// Made-up routes, for looking around and for pictures: the route the made-up week's long hike was planned on, and its
/// first part there and back. The shelf and the model are the real ones; the watch is not.
enum SampleRoutes {
    /// `held`: a route stops at that share on its way, for a picture.
    @MainActor
    static func model(_ made: SampleWatch, _ state: SampleWatch.State, held: Double? = nil) async -> ShelfModel<SavedRoute> {
        let folder = URL.temporaryDirectory.appending(path: "sample-routes", directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
        let shelf = Shelf<SavedRoute>(folder: folder)
        if let route = hike(made) {
            let half = route.points.prefix(route.points.count / 5)
            let short = Route(name: "Walnut Creek, short way", sport: route.sport, points: half + half.reversed())
            _ = try? await shelf.add(short)
            _ = try? await shelf.add(route)
        }
        let link = SampleSendingLink(isAway: state == .away, held: held)
        let model = ShelfModel(shelf: shelf, link: link, files: WatchKind.all.compactMap(\.routes).first) { _, _ in }
        link.heard = { [weak model] in model?.heard($0) }
        model.meet(serial: "sample")
        await model.reload()
        if held != nil, let first = model.items?.first { model.send(first.id) }
        return model
    }

    private static func hike(_ made: SampleWatch) -> Route? {
        let points = made.plannedHike.map {
            Route.Point(latitude: $0.latitude, longitude: $0.longitude, height: $0.elevation)
        }
        return points.count > 1 ? Route(name: "Walnut Creek loop", sport: .hiking, points: points) : nil
    }
}
