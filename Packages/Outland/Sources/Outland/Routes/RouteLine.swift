import Foundation
import WatchLink

/// The line of a route as the watch gets it: thinned, in z16 units, cut into pieces, with its metres counted the way
/// both sides count them (`watch/outland/PHONE.md`).
struct RouteLine: Sendable {
    /// One place of the route before thinning.
    struct Spot: Sendable {
        var at: Point
        var height: Double?
    }

    /// One place where the line comes near something.
    struct Pass {
        /// Metres along the line.
        var at: Double
        /// Metres off the line.
        var off: Double
    }

    static let mostPieces = 64
    static let mostPoints = 250
    /// Metres the thinned line may be off.
    private static let tolerance = 3.0
    /// Points thinned at once: a line that swings from side to side would otherwise take the square of its length.
    private static let stretch = 500
    /// Units from one point of a piece to the next, within what 16 bits hold.
    private static let longestStep = 32_000.0
    /// Units a piece's box may measure.
    private static let widest = 65_535.0
    /// The side of a square of the index, in units.
    private static let cell = 128.0

    /// Whole units, no two the same after one another.
    let points: [Point]
    /// Along the line to each point.
    let metres: [Double]
    /// Each begins with the last point of the one before.
    let pieces: [ClosedRange<Int>]
    /// The segments that pass through each square of the index.
    private let index: [SIMD2<Int32>: [Int]]

    var length: Double { metres[metres.count - 1] }

    /// Metres in one unit in this row.
    static func unit(at y: Double) -> Double {
        40_075_016.7 / MapPlace.around * cos(MapPlace(Point(0, y)).latitude * .pi / 180)
    }

    /// The places of the route, without those that fall on the same unit. A route that crosses the 180th meridian is cut
    /// there, and the longest part is kept.
    static func spots(of points: [Route.Point]) -> [Spot] {
        var parts: [[Spot]] = [[]], lengths: [Double] = [0], before: Route.Point?

        func add(_ point: Route.Point) {
            let at = MapPlace(latitude: point.latitude, longitude: point.longitude).point.rounded(.toNearestOrAwayFromZero)
            let height = point.height.flatMap { $0.isFinite ? min(max($0, -32_768), 32_767) : nil }
            let part = parts.count - 1
            if let last = parts[part].last {
                if last.at == at {
                    if last.height == nil { parts[part][parts[part].count - 1].height = height }
                    return
                }
                lengths[part] += (at - last.at).length
            }
            parts[part].append(Spot(at: at, height: height))
        }

        for var point in points where point.latitude.isFinite && point.longitude.isFinite {
            if abs(point.longitude) > 180 { point.longitude = point.longitude.remainder(dividingBy: 360) }
            if let before, abs(point.longitude - before.longitude) > 180 {
                let edge = before.longitude > 0 ? 180.0 : -180
                // Nothing lies between the two names of the meridian.
                let span = point.longitude + 2 * edge - before.longitude
                let share = span != 0 ? min(max((edge - before.longitude) / span, 0), 1) : 0
                let latitude = before.latitude + (point.latitude - before.latitude) * share
                add(Route.Point(latitude: latitude, longitude: edge, height: before.height))
                parts.append([])
                lengths.append(0)
                add(Route.Point(latitude: latitude, longitude: -edge, height: before.height))
            }
            add(point)
            before = point
        }
        return parts[lengths.indices.max { lengths[$0] < lengths[$1] } ?? 0]
    }

    /// Nil for fewer than two places. Thinned less closely when it would not fit into the pieces there may be.
    init?(_ spots: [Spot]) {
        guard spots.count > 1 else { return nil }
        let places = spots.map(\.at)
        var tolerance = Self.tolerance, points: [Point] = [], pieces: [ClosedRange<Int>] = []
        repeat {
            points = Self.filled(Self.thinned(places, tolerance))
            pieces = Self.split(points)
            tolerance *= 2
        } while pieces.count > Self.mostPieces && tolerance < 100_000
        if pieces.count > Self.mostPieces {
            // Half way around the earth and more: the rest is left off.
            pieces.removeLast(pieces.count - Self.mostPieces)
            points.removeLast(points.count - 1 - pieces[pieces.count - 1].upperBound)
        }
        var metres = [0.0]
        metres.reserveCapacity(points.count)
        for piece in pieces {
            var (north, south) = (points[piece.lowerBound].y, points[piece.lowerBound].y)
            for point in points[piece] { (north, south) = (min(north, point.y), max(south, point.y)) }
            // The watch counts with the middle of the box it is told.
            let unit = Self.unit(at: (north + south) / 2)
            for at in piece.dropFirst() { metres.append(metres[at - 1] + (points[at] - points[at - 1]).length * unit) }
        }
        var index: [SIMD2<Int32>: [Int]] = [:]
        for segment in 0..<points.count - 1 {
            Self.squares(points[segment], points[segment + 1], side: Self.cell) { square in
                if index[square]?.last != segment { index[square, default: []].append(segment) }
            }
        }
        (self.points, self.metres, self.pieces, self.index) = (points, metres, pieces, index)
    }

    /// The squares a segment passes, at least those of places half a side apart along it.
    static func squares(_ from: Point, _ to: Point, side: Double, _ body: (SIMD2<Int32>) -> Void) {
        let along = to - from, steps = max(1, Int((along.length / (side / 2)).rounded(.up)))
        var last: SIMD2<Int32>?
        for step in 0...steps {
            let square = SIMD2<Int32>(((from + along * (Double(step) / Double(steps))) / side).rounded(.down))
            if square != last { body(square) }
            last = square
        }
    }

    /// The segments that may come within `reach` units of a place.
    private func segments(near place: Point, reach: Double) -> [Int] {
        // One side more: a segment may only clip the corner of a square it was not noted in.
        let low = SIMD2<Int32>(((place - reach) / Self.cell).rounded(.down)) &- 1
        let high = SIMD2<Int32>(((place + reach) / Self.cell).rounded(.down)) &+ 1
        var found: [Int] = []
        for x in low.x...high.x {
            for y in low.y...high.y { found += index[SIMD2(x, y)] ?? [] }
        }
        return found
    }

    /// Whether the line comes within `reach` units of a place.
    func isNear(_ place: Point, reach: Double) -> Bool {
        segments(near: place, reach: reach).contains {
            Self.nearest(place, points[$0], points[$0 + 1]).distance <= reach
        }
    }

    /// Each time the line comes within `metres` of a place, in the order of the way, with the nearest point of each.
    func passes(near place: Point, within limit: Double) -> [Pass] {
        let unit = Self.unit(at: place.y)
        guard unit > 0 else { return [] }
        var passes: [Pass] = [], last = (segment: -2, at: 0.0)
        for segment in segments(near: place, reach: limit / unit).sorted() where segment != last.segment {
            let (share, distance) = Self.nearest(place, points[segment], points[segment + 1])
            guard distance * unit <= limit else { continue }
            let at = metres[segment] + (metres[segment + 1] - metres[segment]) * share
            let pass = Pass(at: at, off: distance * unit)
            // The same pass when the line stayed near from one stretch to the next, or left only for a moment.
            let stayed = segment == last.segment + 1 && (points[segment] - place).length * unit <= limit
            if let open = passes.indices.last, stayed || at - last.at < 40 {
                if pass.off < passes[open].off { passes[open] = pass }
            } else {
                passes.append(pass)
            }
            last = (segment, at)
        }
        return passes
    }

    /// The segment that begins at or before so many metres.
    private func segment(at distance: Double) -> Int {
        var (low, high) = (0, points.count - 2)
        while low < high {
            let middle = (low + high + 1) / 2
            if metres[middle] <= distance { low = middle } else { high = middle - 1 }
        }
        return low
    }

    func point(at distance: Double) -> Point {
        let at = segment(at: distance), span = metres[at + 1] - metres[at]
        let share = span > 0 ? min(max((distance - metres[at]) / span, 0), 1) : 0
        return points[at] + (points[at + 1] - points[at]) * share
    }

    /// Where the line leaves the circle of `radius` units around its place at `distance` metres, going on or back. Its
    /// end, when it stays inside.
    func leaving(at distance: Double, radius: Double, forward: Bool) -> Point {
        let centre = point(at: distance)
        var from = centre, walked = 0.0
        var next = segment(at: distance) + (forward ? 1 : 0)
        while points.indices.contains(next) {
            let to = points[next]
            if (to - centre).length >= radius { return Self.onCircle(from, to, centre, radius) }
            // Going round and round inside is not leaving.
            walked += (to - from).length
            if walked > 4 * radius { return to }
            from = to
            next += forward ? 1 : -1
        }
        return from
    }

    /// Where the segment from a point inside a circle to one outside of it crosses it.
    static func onCircle(_ from: Point, _ to: Point, _ centre: Point, _ radius: Double) -> Point {
        let along = to - from, off = from - centre
        let a = (along * along).sum(), b = 2 * (along * off).sum(), c = (off * off).sum() - radius * radius
        guard a > 0 else { return to }
        let share = (-b + max(0, b * b - 4 * a * c).squareRoot()) / (2 * a)
        return from + along * min(max(share, 0), 1)
    }

    /// The nearest place of a segment: how far along it, 0 to 1, and how many units off.
    static func nearest(_ point: Point, _ from: Point, _ to: Point) -> (share: Double, distance: Double) {
        let along = to - from, square = (along * along).sum()
        let share = square > 0 ? min(max(((point - from) * along).sum() / square, 0), 1) : 0
        return (share, (point - from - along * share).length)
    }

    /// Without the points nobody misses (Douglas and Peucker), measured to the stretch between two points and not to the
    /// endless line: a route may go out and back.
    private static func thinned(_ line: [Point], _ tolerance: Double) -> [Point] {
        var keep = [Bool](repeating: false, count: line.count)
        keep[line.count - 1] = true
        var open: [(Int, Int)] = []
        for first in stride(from: 0, to: line.count - 1, by: stretch) {
            keep[first] = true
            open.append((first, min(first + stretch, line.count - 1)))
        }
        while let (first, last) = open.popLast() {
            guard last - first > 1 else { continue }
            var most = -1.0, farthest = first
            for index in first + 1..<last {
                let distance = nearest(line[index], line[first], line[last]).distance
                if distance > most { (most, farthest) = (distance, index) }
            }
            if most * unit(at: line[farthest].y) > tolerance {
                keep[farthest] = true
                open.append((first, farthest))
                open.append((farthest, last))
            }
        }
        // Where one stretch ends and the next begins, a point may be left that nobody misses either.
        for end in stride(from: stretch, to: line.count - 1, by: stretch) {
            var (first, last) = (end - 1, end + 1)
            while !keep[first] { first -= 1 }
            while !keep[last] { last += 1 }
            guard last - first <= 4 * stretch else { continue }
            let room = tolerance / unit(at: line[end].y)
            keep[end] = !(first + 1..<last).allSatisfy { nearest(line[$0], line[first], line[last]).distance <= room }
        }
        // Out and back in a straight line may leave two ends on one unit.
        var out: [Point] = []
        for index in line.indices where keep[index] && out.last != line[index] { out.append(line[index]) }
        return out
    }

    /// With points in between where a step would be too long for 16 bits.
    private static func filled(_ line: [Point]) -> [Point] {
        var out = Array(line.prefix(1))
        for (from, to) in zip(line, line.dropFirst()) {
            let along = to - from, steps = max(1, Int((max(abs(along.x), abs(along.y)) / longestStep).rounded(.up)))
            for step in 1..<steps {
                out.append((from + along * (Double(step) / Double(steps))).rounded(.toNearestOrAwayFromZero))
            }
            out.append(to)
        }
        return out
    }

    private static func split(_ line: [Point]) -> [ClosedRange<Int>] {
        guard line.count > 1 else { return [] }
        var pieces: [ClosedRange<Int>] = [], start = 0, low = line[0], high = line[0]
        for index in 1..<line.count {
            let lower = pointwiseMin(low, line[index]), higher = pointwiseMax(high, line[index])
            if index - start >= mostPoints || (higher - lower).max() > widest {
                pieces.append(start...index - 1)
                start = index - 1
                (low, high) = (pointwiseMin(line[start], line[index]), pointwiseMax(line[start], line[index]))
            } else {
                (low, high) = (lower, higher)
            }
        }
        pieces.append(start...line.count - 1)
        return pieces
    }
}
