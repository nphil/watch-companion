import AppCore
import ScreenData
import WatchLink

/// The saved route an activity was on, with its whole line.
struct TripTrail: Sendable {
    var id: String
    var name: String
    var line: [Place]
    /// Share of the route that was walked, and whether that is all of it.
    var covered: Double
    var isAll: Bool

    /// Away from the screen: boxes first, then the lines of the routes that are near.
    @concurrent
    static func find(_ page: ActivityPage, among routes: [SavedRoute], shelf: Shelf<SavedRoute>) async -> TripTrail? {
        guard page.hasRoute else { return nil }
        let walk = page.moments.compactMap { moment in
            moment.place.map { TrailMatch.Step(place: $0, minute: moment.minute) }
        }
        var near: [TrailMatch.Candidate] = []
        for route in routes {
            let sketch = route.line.map { Place(latitude: $0.latitude, longitude: $0.longitude) }
            guard TrailMatch.couldBe(walk, sketch), let whole = await shelf.route(route.id) else { continue }
            near.append(TrailMatch.Candidate(
                id: route.id, name: route.name,
                line: whole.points.map { Place(latitude: $0.latitude, longitude: $0.longitude) }))
        }
        guard let found = TrailMatch.best(walk, name: page.recordedName, among: near),
              let best = near.first(where: { $0.id == found.id }) else { return nil }
        return TripTrail(id: best.id, name: best.name, line: best.line, covered: found.covered, isAll: found.isAll)
    }
}
