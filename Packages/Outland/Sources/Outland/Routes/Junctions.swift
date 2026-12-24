import Foundation

/// Finds the turns of a route in the maps: where another path or road branches off the line, how the line goes on there.
/// A bend without a junction is none: nobody can go wrong there.
///
/// The paths and roads near the line become a net of points and the ways between them. A point with three ways or more is
/// a junction; at each of those the line passes, the directions of the ways are held against the line's own.
struct Junctions {
    struct Turn {
        /// Metres along the line.
        var at: Double
        /// Degrees from the way in to the way out, to the right.
        var angle: Double
        var kind: Cue.Kind
    }

    /// Metres. A junction this near to the line belongs to it: a recorded track is up to 10 m off the map's line.
    private static let near = 12.0
    /// Metres. Points where ways meet that lie this close are one junction: paths often join a few metres apart.
    private static let joined = 15.0
    /// Metres. Where the directions of the line and of the ways are taken; a way that ends before is no branch.
    private static let radius = 25.0
    /// Degrees. The line comes or goes on a way of the junction that points at most this far from its own direction.
    private static let follows = 35.0
    /// Degrees. A way that leaves this much off the way the line comes by and the one it goes on by branches off.
    private static let branching = 35.0
    /// Degrees. A branch this close to the way on looks right as well.
    private static let alike = 60.0
    /// Degrees of turn below which the line goes straight on.
    private static let straight = 30.0
    /// Metres. What is found this close together is one junction.
    private static let together = 30.0
    /// Units of the closest zoom level. Ways this close meet: what a tile's pixels and the thinning of lines move them.
    private static let meet = 2.0

    private let line: RouteLine
    private var places: [Point] = []
    private var ways: [[Int]] = []

    /// `tile`: the content of a tile of the maps, nil where there is none.
    static func turns(along line: RouteLine, tile: (Tile) -> Data?) -> [Turn] {
        var junctions = Junctions(line: line)
        junctions.connect(junctions.segments(tile))
        return junctions.turns()
    }

    // MARK: The paths and roads near the line

    private func segments(_ tile: (Tile) -> Data?) -> [(Point, Point)] {
        let zoom = MapMaker.zooms.upperBound, side = Double(MapFile.units << (MapFile.closestZoom - zoom))
        // Metres beyond the line that a junction's ways are followed.
        let margin = Self.near + Self.radius + 5
        var wanted: Set<SIMD2<Int32>> = []
        for (from, to) in zip(line.points, line.points.dropFirst()) {
            let reach = margin / max(RouteLine.unit(at: from.y), 0.01)
            RouteLine.squares(from, to, side: side / 2) { square in
                let corner = Point(Double(square.x), Double(square.y)) * (side / 2)
                let low = ((corner - reach) / side).rounded(.down), high = ((corner + side / 2 + reach) / side).rounded(.down)
                for x in Int32(low.x)...Int32(high.x) {
                    for y in Int32(low.y)...Int32(high.y) { wanted.insert(SIMD2(x, y)) }
                }
            }
        }
        var segments: [(Point, Point)] = [], seen: Set<SIMD4<Int32>> = []

        func take(_ content: Data, _ at: Tile) {
            let scale = Double(1 << (MapFile.closestZoom - at.z))
            let corner = Point(Double(at.x), Double(at.y)) * Double(MapFile.units)
            Self.paths(content) { pixels in
                var before: Point?
                for pixel in pixels {
                    let point = (corner + pixel) * scale
                    defer { before = point }
                    guard let before, before != point else { continue }
                    let middle = (before + point) / 2
                    let reach = (point - before).length / 2 + margin / max(RouteLine.unit(at: middle.y), 0.01)
                    guard line.isNear(middle, reach: reach) else { continue }
                    let (a, b) = before.x < point.x || before.x == point.x && before.y < point.y ? (before, point) : (point, before)
                    // Two names for one way draw it twice.
                    guard seen.insert(SIMD4(Int32(a.x), Int32(a.y), Int32(b.x), Int32(b.y))).inserted else { continue }
                    segments.append((a, b))
                }
            }
        }

        let all = 1 << zoom
        for square in wanted.sorted(by: { ($0.y, $0.x) < ($1.y, $1.x) })
        where (0..<all).contains(Int(square.x)) && (0..<all).contains(Int(square.y)) {
            let (x, y) = (Int(square.x), Int(square.y))
            if let content = tile(Tile(z: zoom, x: x, y: y)) {
                take(content, Tile(z: zoom, x: x, y: y))
            } else {
                // Maps of an older kind have tiles of the closest zoom level.
                for child in 0..<4 {
                    let at = Tile(z: MapFile.closestZoom, x: 2 * x + child % 2, y: 2 * y + child / 2)
                    if let content = tile(at) { take(content, at) }
                }
            }
        }
        return segments
    }

    /// The paths and roads of a tile, as pixels. The layout is described in `maps/tools/build_map_pack.py`.
    private static func paths(_ content: Data, _ body: ([Point]) -> Void) {
        let bytes = [UInt8](content)
        guard bytes.count >= 5, bytes[0] == UInt8(ascii: "W"), bytes[1] == 2 else { return }
        var at = 5
        for _ in 0..<(Int(bytes[3]) << 8 | Int(bytes[4])) {
            guard at + 6 <= bytes.count else { return }
            let kind = bytes[at], count = Int(bytes[at + 1])
            at += 6
            guard at + 2 * count <= bytes.count else { return }
            if (Kind.track.rawValue...Kind.longTrail.rawValue).contains(kind) {
                body((0..<count).map { Point(Double(bytes[at + 2 * $0]), Double(bytes[at + 2 * $0 + 1])) })
            }
            at += 2 * count
        }
    }

    // MARK: The net

    /// Makes points and ways of the segments: they meet where they end on one another and where they cross.
    private mutating func connect(_ segments: [(Point, Point)]) {
        var found: [SIMD2<Int32>: [Int]] = [:]
        func square(_ point: Point, _ side: Double) -> SIMD2<Int32> { SIMD2<Int32>((point / side).rounded(.down)) }
        /// The point there, a new one if there is none yet.
        func point(_ place: Point) -> Int {
            let low = square(place - Self.meet, 16), high = square(place + Self.meet, 16)
            for x in low.x...high.x {
                for y in low.y...high.y {
                    if let known = found[SIMD2(x, y)]?.first(where: { (places[$0] - place).length <= Self.meet }) { return known }
                }
            }
            places.append(place)
            found[square(place, 16), default: []].append(places.count - 1)
            return places.count - 1
        }
        let ends = segments.map { (point($0.0), point($0.1)) }.filter { $0.0 != $0.1 }

        var through: [SIMD2<Int32>: [Int]] = [:]
        var cuts = [[(share: Double, point: Int)]](repeating: [], count: ends.count)
        for (at, (a, b)) in ends.enumerated() {
            var near: Set<Int> = []
            RouteLine.squares(places[a], places[b], side: 32) { square in
                for x in square.x - 1...square.x + 1 {
                    for y in square.y - 1...square.y + 1 { near.formUnion(through[SIMD2(x, y)] ?? []) }
                }
            }
            for other in near.sorted() {
                let (c, d) = ends[other]
                guard a != c, a != d, b != c, b != d,
                      let (here, there) = Self.crossing(places[a], places[b], places[c], places[d]) else { continue }
                let cross = point(places[a] + (places[b] - places[a]) * here)
                cuts[at].append((here, cross))
                cuts[other].append((there, cross))
            }
            RouteLine.squares(places[a], places[b], side: 32) { through[$0, default: []].append(at) }
        }
        // Where one ends on the middle of another.
        for (at, (a, b)) in ends.enumerated() {
            var near: Set<Int> = []
            RouteLine.squares(places[a], places[b], side: 16) { square in
                for x in square.x - 1...square.x + 1 {
                    for y in square.y - 1...square.y + 1 { near.formUnion(found[SIMD2(x, y)] ?? []) }
                }
            }
            for other in near.sorted() where other != a && other != b {
                let (share, distance) = RouteLine.nearest(places[other], places[a], places[b])
                if distance <= Self.meet, share > 0, share < 1 { cuts[at].append((share, other)) }
            }
        }

        var ways = [[Int]](repeating: [], count: places.count)
        for (at, (a, b)) in ends.enumerated() {
            var from = a
            for to in cuts[at].sorted(by: { $0.share < $1.share }).map(\.point) + [b] where to != from {
                if !ways[from].contains(to) {
                    ways[from].append(to)
                    ways[to].append(from)
                }
                from = to
            }
        }
        self.ways = ways
    }

    /// How far along each segment they cross; nil when they do not.
    private static func crossing(_ a: Point, _ b: Point, _ c: Point, _ d: Point) -> (Double, Double)? {
        let first = b - a, second = d - c, start = c - a
        let turn = first.x * second.y - first.y * second.x
        guard turn != 0 else { return nil }
        let here = (start.x * second.y - start.y * second.x) / turn, there = (start.x * first.y - start.y * first.x) / turn
        return here > 0 && here < 1 && there > 0 && there < 1 ? (here, there) : nil
    }

    // MARK: The turns

    private func turns() -> [Turn] {
        var found: [(turn: Turn, off: Double)] = [], done: Set<Int> = []
        for at in places.indices where ways[at].count > 2 && !done.contains(at) {
            let junction = junction(at, without: done)
            done.formUnion(junction.points)
            let unit = RouteLine.unit(at: junction.centre.y)
            let passes = line.passes(near: junction.centre, within: Self.near + junction.spread * unit)
            if passes.isEmpty { continue }
            let radius = Self.radius / unit
            let arms = junction.points.sorted().flatMap { from in
                ways[from].filter { !junction.points.contains($0) }.compactMap {
                    direction(from: from, over: $0, of: junction.points, radius: radius)
                }
            }
            // Ends of the route are no turns.
            for pass in passes where pass.at >= 15 && line.length - pass.at >= 15 {
                if let turn = turn(at: pass.at, arms, radius: radius) { found.append((turn, pass.off)) }
            }
        }
        // Of what lies close together the sharpest turn counts.
        var turns: [Turn] = [], start = -Double.infinity, off = 0.0
        for entry in found.sorted(by: { ($0.turn.at, $0.off) < ($1.turn.at, $1.off) }) {
            if entry.turn.at - start > Self.together {
                (start, off) = (entry.turn.at, entry.off)
                turns.append(entry.turn)
                continue
            }
            let last = turns[turns.count - 1]
            if (abs(entry.turn.angle), -entry.off) > (abs(last.angle), -off) {
                (turns[turns.count - 1], off) = (entry.turn, entry.off)
            }
        }
        return turns
    }

    /// The junction at a point where ways meet: with the others close by and what lies between them. `spread`: units from
    /// its middle to the farthest of the points where ways meet.
    private func junction(_ first: Int, without done: Set<Int>) -> (points: Set<Int>, centre: Point, spread: Double) {
        let reach = Self.joined / RouteLine.unit(at: places[first].y)
        var from = [first: first], open = [first]
        while let here = open.popLast() {
            for next in ways[here] where from[next] == nil && (places[next] - places[first]).length <= reach {
                from[next] = here
                open.append(next)
            }
        }
        let meetings = from.keys.filter { ways[$0].count > 2 && !done.contains($0) }.sorted()
        var points: Set<Int> = [first]
        for meeting in meetings {
            var at = meeting
            while points.insert(at).inserted, let back = from[at] { at = back }
        }
        let centre = meetings.reduce(Point.zero) { $0 + places[$1] } / Double(meetings.count)
        return (points, centre, meetings.map { (places[$0] - centre).length }.max() ?? 0)
    }

    /// The direction a way out of a junction has where it leaves the circle around its own start, going on as straight as
    /// it can where it meets others. Nil when it ends before.
    private func direction(from junction: Int, over first: Int, of points: Set<Int>, radius: Double) -> Double? {
        let centre = places[junction]
        var before = junction, here = first
        for _ in 0..<200 {
            if (places[here] - centre).length >= radius {
                return Self.bearing(centre, RouteLine.onCircle(places[before], places[here], centre, radius))
            }
            let heading = Self.bearing(places[before], places[here])
            var best: (way: Int, off: Double)?
            for next in ways[here] where next != before && !points.contains(next) {
                let off = abs(Self.difference(Self.bearing(places[here], places[next]), heading))
                if off < best?.off ?? .infinity { best = (next, off) }
            }
            guard let best else { return nil }
            (before, here) = (here, best.way)
        }
        return nil
    }

    /// The line says which ways of the junction it takes; the angles are those of the map's ways, which do not wobble as a
    /// recorded line does.
    private func turn(at distance: Double, _ arms: [Double], radius: Double) -> Turn? {
        let here = line.point(at: distance)
        /// The way that goes on where the line does; nil when none does, and then the line only passes by.
        func taken(forward: Bool) -> Double? {
            let heading = Self.bearing(here, line.leaving(at: distance, radius: radius, forward: forward))
            func off(_ arm: Double) -> Double { abs(Self.difference(arm, heading)) }
            return arms.min { off($0) < off($1) }.flatMap { off($0) <= Self.follows ? $0 : nil }
        }
        guard let comes = taken(forward: false), let goes = taken(forward: true) else { return nil }
        let branches = arms.filter {
            abs(Self.difference($0, comes)) > Self.branching && abs(Self.difference($0, goes)) > Self.branching
        }
        guard !branches.isEmpty else { return nil }
        let angle = Self.difference(goes, comes + 180), size = abs(angle)
        let kind: Cue.Kind
        if size < Self.straight {
            let sides = branches.map { Self.difference($0, goes) }.filter { abs($0) <= Self.alike }
            if sides.isEmpty { return nil }
            kind = sides.allSatisfy { $0 > 0 } ? .slightLeft : sides.allSatisfy { $0 < 0 } ? .slightRight : .straight
        } else if size < 60 {
            kind = angle < 0 ? .slightLeft : .slightRight
        } else if size < 120 {
            kind = angle < 0 ? .left : .right
        } else if size < 165 {
            kind = angle < 0 ? .sharpLeft : .sharpRight
        } else {
            kind = .turnBack
        }
        return Turn(at: distance, angle: angle, kind: kind)
    }

    /// Degrees clockwise from north.
    private static func bearing(_ from: Point, _ to: Point) -> Double {
        atan2(to.x - from.x, from.y - to.y) * 180 / .pi
    }

    /// From one direction to another the short way round, degrees to the right.
    private static func difference(_ to: Double, _ from: Double) -> Double {
        (to - from).remainder(dividingBy: 360)
    }
}
