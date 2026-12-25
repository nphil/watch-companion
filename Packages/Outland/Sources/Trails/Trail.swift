import Foundation
import Outland
import WatchLink

/// Where trails come from: the open map of the world (`TrailFinder`), or made-up ones to look around with.
public protocol TrailSource: Sendable {
    /// What was found so far, again and again until all of it is there, in no order. Whoever stops listening stops the
    /// search. It fails with an `AreaError`.
    func trails(in region: TrailRegion) -> AsyncThrowingStream<TrailSearch, any Error>
    /// The heights along a trail. Ask as often as you like: it is worked out once.
    func profile(of trail: Trail) async throws -> TrailProfile
    /// The whole line of a trail with its heights, from its start to its end.
    func route(of trail: Trail) async throws -> Route
}

/// How far a search is.
public struct TrailSearch: Equatable, Sendable {
    /// 0 to 1, never falling.
    public var share: Double
    public var trails: [Trail]
    public var isDone: Bool

    public init(share: Double, trails: [Trail], isDone: Bool) {
        (self.share, self.trails, self.isDone) = (share, trails, isDone)
    }
}

/// A piece of land, in degrees.
public struct TrailRegion: Hashable, Sendable {
    public var south, west, north, east: Double

    public init(south: Double, west: Double, north: Double, east: Double) {
        (self.south, self.west, self.north, self.east) = (south, west, north, east)
    }

    /// The square around a place whose edges are so many metres away from it.
    public init(around place: MapPlace, metres: Double = 12_500) {
        let up = metres / 111_195, across = up / max(cos(place.latitude * .pi / 180), 0.05)
        self.init(south: max(place.latitude - up, -85), west: max(place.longitude - across, -180),
                  north: min(place.latitude + up, 85), east: min(place.longitude + across, 180))
    }

    /// Around all of a line, which has a point at least.
    init(around line: [MapPlace]) {
        let latitudes = line.map(\.latitude), longitudes = line.map(\.longitude)
        self.init(south: latitudes.min() ?? 0, west: longitudes.min() ?? 0,
                  north: latitudes.max() ?? 0, east: longitudes.max() ?? 0)
    }

    public var middle: MapPlace { MapPlace(latitude: (south + north) / 2, longitude: (west + east) / 2) }
}

/// A trail to walk: one line from end to end, put together from all the pieces that carry its name.
public struct Trail: Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        /// A path or a greenway with a name.
        case path
        /// A dirt road with a name.
        case track
        /// A signed route: it has a name of its own and may run over many paths and roads.
        case signed
    }

    /// The same in every search and every version of the app, as long as the open map calls the trail what it does now.
    public let id: String
    public let name: String
    public let kind: Kind
    /// Who says that there is such a trail, when it is one the open map lacks: "U.S. Forest Service". Nil for the open map.
    public let publisher: String?
    /// Along the line, one way.
    public let metres: Double
    /// It ends where it began.
    public let isLoop: Bool
    /// It goes on beyond what was loaded: `metres` is what it has at least.
    public let isOpenEnded: Bool
    /// A road or a car park is about as near to its end as to its start: one may as well walk it the other way round.
    public let canStartAtEnd: Bool
    /// The line for a small picture and for measuring: 80 points at most, the first and the last of the whole one among them.
    public let line: [MapPlace]
    public let box: TrailRegion
    /// The whole line.
    let way: [MapPlace]
    /// The whole line, for a map that somebody zooms into.
    public var wholeLine: [MapPlace] { way }
    /// A ring: any of its places can be the first.
    let isRing: Bool

    public var start: MapPlace { line[0] }

    /// `way`: two points at least.
    public init(id: String, name: String, kind: Kind = .path, way: [MapPlace], isLoop: Bool = false, isOpenEnded: Bool = false,
                canStartAtEnd: Bool = false, publisher: String? = nil) {
        self.init(id: id, name: name, kind: kind, way: way, isLoop: isLoop, isOpenEnded: isOpenEnded, canStartAtEnd: canStartAtEnd,
                  isRing: false, publisher: publisher)
    }

    init(id: String, name: String, kind: Kind, way: [MapPlace], isLoop: Bool, isOpenEnded: Bool, canStartAtEnd: Bool = false, isRing: Bool,
         publisher: String? = nil) {
        precondition(way.count > 1, "a trail is a line")
        (self.id, self.name, self.kind, self.way, self.isLoop, self.isOpenEnded) = (id, name, kind, way, isLoop, isOpenEnded)
        (self.canStartAtEnd, self.isRing, self.publisher) = (canStartAtEnd, isRing, publisher)
        metres = way.distances().last ?? 0
        line = Self.thinned(way)
        box = TrailRegion(around: way)
    }

    /// The same trail with another line or id.
    func with(id: String? = nil, way: [MapPlace]? = nil, canStartAtEnd: Bool? = nil) -> Trail {
        Trail(id: id ?? self.id, name: name, kind: kind, way: way ?? self.way, isLoop: isLoop, isOpenEnded: isOpenEnded,
              canStartAtEnd: canStartAtEnd ?? self.canStartAtEnd, isRing: isRing, publisher: publisher)
    }

    /// The 80 points that matter most: again and again the line is split where it strays farthest from the straight one.
    private static func thinned(_ way: [MapPlace]) -> [MapPlace] {
        let points = way.map(\.point)
        func stretch(_ first: Int, _ last: Int) -> (first: Int, last: Int, at: Int, off: Double) {
            let from = points[first], along = points[last] - from, length = along.length
            var most = 0.0, farthest = first
            for index in first..<last {
                let off = points[index] - from
                let distance = length > 0 ? abs(along.y * off.x - along.x * off.y) / length : off.length
                if distance > most { (most, farthest) = (distance, index) }
            }
            return (first, last, farthest, most)
        }
        var kept = [0, way.count - 1], open = [stretch(0, way.count - 1)]
        // Half a unit is about a metre: nobody sees less.
        while kept.count < 80, let next = open.indices.max(by: { open[$0].off < open[$1].off }), open[next].off > 0.5 {
            let split = open.remove(at: next)
            kept.append(split.at)
            open += [stretch(split.first, split.at), stretch(split.at, split.last)]
        }
        return kept.sorted().map { way[$0] }
    }
}

/// Two are the same when they would look the same in a list and on a map: nobody compares all their points for that.
extension Trail: Hashable {
    public static func == (one: Trail, other: Trail) -> Bool {
        one.id == other.id && one.name == other.name && one.kind == other.kind && one.metres == other.metres
            && one.isLoop == other.isLoop && one.isOpenEnded == other.isOpenEnded && one.start == other.start
            && one.canStartAtEnd == other.canStartAtEnd && one.publisher == other.publisher
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

extension [MapPlace] {
    /// Metres along the line to each of its points.
    func distances() -> [Double] {
        Route(name: "", points: map { Route.Point(latitude: $0.latitude, longitude: $0.longitude) }).distances()
    }
}
