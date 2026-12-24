import Foundation
import WatchLink

/// The land a route runs through, as far as the maps on this phone show it.
public struct RouteLand: Equatable, Sendable {
    /// The maps that show it, in the order they come along the way.
    public var maps: [ShelfMap]
    /// Where a map is missing: one made around each of these (`MapShelf.make(around:)`) closes the gaps. In the order of
    /// the way, and the first 50 at most.
    public var missing: [MapPlace]

    public init(maps: [ShelfMap] = [], missing: [MapPlace] = []) {
        (self.maps, self.missing) = (maps, missing)
    }
}

extension MapShelf {
    /// Units from one place looked at to the next: about 200 m. Files come from anywhere: on a way around the world the
    /// places are farther apart, so that they never become more than `mostPlaces`.
    private static let pace = 100.0, mostPlaces = 20_000.0
    private static let mostMissing = 50
    /// Units that a map made for a route shows on every side of it: about 800 m, so that nobody walks along its edge.
    private static let margin = 400.0

    /// Takes a moment for a long route: not for the main thread.
    public func land(along route: Route) -> RouteLand {
        let files = state.withLock { $0.files }
        // What is nearest to being on the watch comes first, then what is newest.
        let known = maps.compactMap { map in files[map.id].map { (map: map, file: $0) } }.sorted {
            let ranks = (Self.rank($0.map.state), Self.rank($1.map.state))
            return ranks.0 == ranks.1 ? $0.map.info.made > $1.map.info.made : ranks.0 < ranks.1
        }
        var along: [(map: ShelfMap, file: MapFile)] = [], gaps: [Point] = []
        for place in Self.places(along: route) where !along.contains(where: { $0.file.shows(place) }) {
            if let next = known.first(where: { $0.file.shows(place) }) { along.append(next) } else { gaps.append(place) }
        }
        return RouteLand(maps: along.map(\.map), missing: Self.closing(gaps))
    }

    /// Puts maps before all others, in this order: they go to the watch, and what finds no room there are others.
    public func bringFirst(_ ids: [String]) {
        change { state in
            for id in ids.reversed() where state.files[id] != nil { Self.bring(id, &state) }
        }
    }

    private static func rank(_ state: ShelfMap.State) -> Int {
        switch state {
        case .onWatch: 0
        case .sending: 1
        case .waiting: 2
        case .onPhone: 3
        }
    }

    /// Both ends of the route and places between them, none farther than a pace from the one before.
    private static func places(along route: Route) -> [Point] {
        let spots = RouteLine.spots(of: route.points)
        guard var last = spots.first?.at, let end = spots.last?.at else { return [] }
        let whole = zip(spots, spots.dropFirst()).reduce(0) { $0 + ($1.1.at - $1.0.at).length }
        let pace = max(pace, whole / mostPlaces)
        var places = [last]
        for spot in spots.dropFirst() {
            let way = spot.at - last, length = way.length
            guard length >= pace else { continue }
            let from = last
            for step in 1...Int(length / pace) { places.append(from + way * (Double(step) * pace / length)) }
            last = places[places.count - 1]
        }
        return last == end ? places : places + [end]
    }

    /// Where to make maps so that they show all `gaps`, which come in the order of the way: each as far along as it can
    /// be and still show everything from the first gap on.
    private static func closing(_ gaps: [Point]) -> [MapPlace] {
        var gaps = gaps, found: [MapPlace] = []
        while let first = gaps.first, found.count < mostMissing {
            var best = (place: first, shows: 0)
            for place in gaps {
                let area = AreaMaker.area(around: place)
                let shows = gaps.prefix { area.contains($0, margin: margin) }.count
                if shows == 0 { break }  // too far along to show the first one
                if shows > best.shows { best = (place, shows) }
            }
            found.append(MapPlace(best.place))
            let area = AreaMaker.area(around: best.place)
            gaps.removeFirst()
            gaps.removeAll { area.contains($0) }
        }
        return found
    }
}

extension MapFile {
    /// Whether its closest zoom level reaches there.
    fileprivate func shows(_ place: Point) -> Bool { rectangles.last?.contains(place) == true }
}

extension Rectangle {
    /// Whether a place, in z16 units, lies in it and that far from its edges.
    fileprivate func contains(_ place: Point, margin: Double = 0) -> Bool {
        let edge = Double(MapFile.units << (MapFile.closestZoom - z))
        let low = Point(Double(x), Double(y)) * edge + margin
        let high = Point(Double(x + width), Double(y + height)) * edge - margin
        return all(place .>= low) && all(place .<= high)
    }
}
