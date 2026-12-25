import Outland
import WatchLink

/// Where a route comes from that somebody draws by touching a map: the trails, paths and small roads of the open map of the
/// world (`TrailFinder`), or made-up ones to look around with. What fails, fails with an `AreaError`.
public protocol WaySource: Sendable {
    /// The place on a trail, a path or a road that a touch means: the nearest one, but a fork rather than the metre beside
    /// it. Nil when there is none within so many metres.
    func nearestWay(to place: MapPlace, within metres: Double) async throws -> MapPlace?
    /// How somebody on foot goes from one place to another. `walked`: lines that are behind them already; those are taken
    /// again only when every other way is far longer.
    func way(from start: MapPlace, to end: MapPlace, avoiding walked: [[MapPlace]]) async throws -> Leg
    /// The line with its heights, spaced like the route of a trail, so that both say the same about a climb.
    func route(along line: [MapPlace], name: String) async throws -> Route
}

/// A route from one touch to the next.
public struct Leg: Equatable, Sendable {
    /// From the one place to the other, both among its points.
    public let line: [MapPlace]
    /// Along the line.
    public let metres: Double
    /// The parts of the line that follow no way on the map: straight over the land, whatever is there.
    public let straight: [[MapPlace]]
    /// Metres of it on ways that are private or closed, says the map: many a forest road behind a gate, too, where one may walk.
    public let closed: Double
    /// Metres of it along what was to be avoided.
    public let repeated: Double

    /// `line`: two points at least.
    public init(line: [MapPlace], straight: [[MapPlace]] = [], closed: Double = 0, repeated: Double = 0) {
        precondition(line.count > 1, "a leg is a line")
        (self.line, self.straight, self.closed, self.repeated) = (line, straight, closed, repeated)
        metres = line.distances().last ?? 0
    }
}
