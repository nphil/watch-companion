import Foundation
import Outland

/// The ways of one tile as a net: stretches between the places where one can turn from one way into another.
struct WayNet: Sendable {
    struct Stretch: Sendable {
        var from: Int, to: Int
        var line: [Point]
        var length: Double
        /// For each unit of it, how little somebody on foot likes to walk there: 1, gladly.
        var dislike: Double
        /// The trail it belongs to, by its name.
        var trail: String?
        var isRoad = false
        /// Private or closed, says the map.
        var isClosed = false
        /// Not on the map: a few steps over the land, from the end of a path to the next way.
        var isStep = false

        init(line: [Point], dislike: Double, trail: String? = nil, isRoad: Bool = false, isClosed: Bool = false, isStep: Bool = false) {
            (from, to, self.line, length, self.dislike) = (0, 0, line, line.length, dislike)
            (self.trail, self.isRoad, self.isClosed, self.isStep) = (trail, isRoad, isClosed, isStep)
        }

        func other(_ place: Int) -> Int { place == from ? to : from }
        func line(from place: Int) -> [Point] { place == from ? line : line.reversed() }
    }

    private(set) var places: [Point] = []
    private(set) var stretches: [Stretch] = []
    /// The stretches at each place, one that comes back to it twice.
    private(set) var doors: [[Int]] = []
    /// The places at the edges of the tile: ways go on in the next one there.
    private(set) var rims: Set<Int> = []
    let parking: [Point]

    /// Units, about 50 m. A path that ends so near to another way leads there: across a car park, over a verge. Nobody drew it.
    private static let steps = 25.0
    /// Units around a tile that it shows as well, a little less than that.
    private static let margin = 15.0

    private let low: Point, high: Point

    init(_ ways: AllWays, _ named: NamedWays, tile: Tile) {
        low = Point(Double(tile.x), Double(tile.y)) * OpenMap.edge
        high = low + OpenMap.edge
        parking = ways.parking
        let own = ways.ways.filter { $0.dislike < .infinity }, all = own + ways.outside, weave = Weave(all.map(\.line))
        var cuts = [[Weave.Spot]](repeating: [], count: all.count), steps: [(from: Point, to: Weave.Spot)] = [], ends: [Point] = []
        for (one, other) in weave.crossings(of: { $0 < own.count && !all[$0].isOffGround }) {
            cuts[one.line].append(one)
            cuts[other.line].append(other)
        }
        for (index, way) in all.enumerated() {
            for isLast in [false, true] {
                let touched = weave.near(index, atLast: isLast, within: Places.meet)
                for (spot, _) in touched { cuts[spot.line].append(spot) }
                let end = way.line[isLast ? way.line.count - 1 : 0], beyond = beyond(end)
                guard touched.isEmpty, !way.isRoad, !isAtRim(end), beyond < Self.margin else { continue }
                if beyond > -Self.margin { ends.append(end) }
                let near = weave.near(index, atLast: isLast, within: Self.steps).filter { $0.spot.line < own.count && !all[$0.spot.line].isOffGround }
                if let next = near.min(by: { $0.far < $1.far }) {
                    cuts[next.spot.line].append(next.spot)
                    steps.append((end, next.spot))
                }
            }
        }
        let signs = named.ways.flatMap { way in way.lines.map { _ in (way.name, way.kind) } }, trails = Weave(named.ways.flatMap(\.lines))
        /// It has a name or a sign for hikers. The two layers of a tile say so about different pieces of the same line. A name
        /// of its own is what people know, before that of a long route over it.
        func trail(along line: [Point]) -> String? {
            let length = line.length, ranks: [Trail.Kind] = [.path, .track, .signed]
            let here = [0.2, 0.5, 0.8].map { share in trails.near(line.point(at: length * share), within: 1).map { signs[$0.spot.line] } }
            guard here.allSatisfy({ !$0.isEmpty }) else { return nil }
            let all = here[1].filter { sign in here.allSatisfy { $0.contains { $0.0 == sign.0 } } }
            return (all.isEmpty ? here[1] : all).min { (ranks.firstIndex(of: $0.1)!, $0.0) < (ranks.firstIndex(of: $1.1)!, $1.0) }?.0
        }
        var known = Places()
        // First, so that a fork right beside the edge does not take their place.
        for way in own { for end in [way.line[0], way.line[way.line.count - 1]] where isAtRim(end) { _ = known.place(end) } }
        func add(_ stretch: Stretch) {
            var stretch = stretch
            (stretch.from, stretch.to) = (known.place(stretch.line[0]), known.place(stretch.line[stretch.line.count - 1]))
            if stretch.from != stretch.to || stretch.length > 8 * Places.meet { stretches.append(stretch) }
        }
        for (way, cuts) in zip(own, cuts) {
            for line in way.line.cut(at: cuts) {
                let trail = way.isClosed ? nil : trail(along: line)
                add(Stretch(line: line, dislike: trail == nil ? way.dislike : way.isRoad ? 1.1 : 1, trail: trail, isRoad: way.isRoad, isClosed: way.isClosed))
            }
        }
        for (from, to) in steps { add(Stretch(line: [from, to.point], dislike: 1, isStep: true)) }
        let far = Set(ends.map { known.place($0) })
        places = known.points
        doors = [[Int]](repeating: [], count: known.points.count)
        for (index, stretch) in stretches.enumerated() {
            doors[stretch.from].append(index)
            doors[stretch.to].append(index)
        }
        rims = Set(places.indices.filter { !doors[$0].isEmpty && (isAtRim(places[$0]) || far.contains($0)) })
    }

    /// Units from the edge of the tile, less than nothing inside.
    private func beyond(_ point: Point) -> Double { max((low - point).max(), (point - high).max()) }

    private func isAtRim(_ point: Point) -> Bool { abs(beyond(point)) < 0.01 }

    /// Where the way may go on in another tile from one of `rims`, as steps to that tile. Beside a corner that may be the one
    /// across, when the way cuts off so little of the one between them that nothing of it is left.
    func neighbours(of place: Int) -> [SIMD2<Int>] {
        let point = places[place], room = isAtRim(point) ? Places.meet : Self.margin
        return [-1, 0, 1].flatMap { x in [-1, 0, 1].map { SIMD2(x, $0) } }.filter { step in
            let shift = Point(Double(step.x), Double(step.y)) * OpenMap.edge
            return step != SIMD2(0, 0) && all(point .>= low + shift - room) && all(point .<= high + shift + room)
        }
    }

    /// Several ways meet there, or one ends.
    func isFork(_ place: Int) -> Bool { doors[place].count != 2 && !isAtRim(places[place]) }
}

extension [Point] {
    /// The point so many units along the line.
    func point(at far: Double) -> Point {
        var left = far
        for (from, to) in zip(self, dropFirst()) {
            let step = (to - from).length
            if step >= left, step > 0 { return from + (to - from) * (left / step) }
            left -= step
        }
        return self[count - 1]
    }
}
