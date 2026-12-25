import Outland
import Trails
import WatchLink

extension TrailFinder: WaySource {
    public func nearestWay(to place: MapPlace, within metres: Double) async throws -> MapPlace? { nil }
    public func way(from start: MapPlace, to end: MapPlace, avoiding walked: [[MapPlace]]) async throws -> Leg {
        Leg(line: [start, end], straight: [[start, end]])
    }
    public func route(along line: [MapPlace], name: String) async throws -> Route {
        Route(name: name, sport: .hiking, points: line.map { Route.Point(latitude: $0.latitude, longitude: $0.longitude) })
    }
}
