import Foundation
import Outland

/// Finds where lines meet, by a grid of all their segments.
struct Weave {
    /// A place on one of the lines.
    struct Spot {
        var line: Int, segment: Int
        /// Of that segment, 0 to 1.
        var share: Double
        var point: Point
    }

    private static let side = 32.0
    private let lines: [[Point]]
    /// Units along each line to each of its points.
    private let along: [[Double]]
    private var cells: [SIMD2<Int32>: [(line: Int, segment: Int)]] = [:]

    init(_ lines: [[Point]]) {
        self.lines = lines
        along = lines.map { line in zip(line, line.dropFirst()).reduce(into: [0]) { $0.append($0[$0.count - 1] + ($1.1 - $1.0).length) } }
        for (line, points) in lines.enumerated() {
            for (segment, (from, to)) in zip(points, points.dropFirst()).enumerated() {
                // A long one bit by bit, or it would lie in cells far from it.
                let bits = Swift.max(1, ((to - from).length / Self.side).rounded(.up)), step = (to - from) / bits
                for bit in 0..<Int(bits) {
                    let start = from + step * Double(bit), end = start + step
                    Self.each(from: pointwiseMin(start, end), to: pointwiseMax(start, end)) { cell in
                        if let last = cells[cell]?.last, last == (line, segment) { return }
                        cells[cell, default: []].append((line, segment))
                    }
                }
            }
        }
    }

    /// The places where two lines cross or touch, or one does so with itself, on both of them. Some come more than once.
    func crossings(of isLevel: (Int) -> Bool) -> [(Spot, Spot)] {
        var found: [(Spot, Spot)] = []
        for segments in cells.values {
            let segments = segments.filter { isLevel($0.line) }
            for (index, one) in segments.enumerated() {
                let from = lines[one.line][one.segment], along = lines[one.line][one.segment + 1] - from
                for other in segments[(index + 1)...] where one.line != other.line || abs(one.segment - other.segment) > 1 {
                    let start = lines[other.line][other.segment], across = lines[other.line][other.segment + 1] - start
                    let turn = along.x * across.y - along.y * across.x, gap = start - from
                    guard abs(turn) > 1e-9,
                          let share = Self.share((gap.x * across.y - gap.y * across.x) / turn, along),
                          let theirs = Self.share((gap.x * along.y - gap.y * along.x) / turn, across) else { continue }
                    found.append((Spot(line: one.line, segment: one.segment, share: share, point: from + along * share),
                                  Spot(line: other.line, segment: other.segment, share: theirs, point: start + across * theirs)))
                }
            }
        }
        return found
    }

    /// Of a segment, which may end a metre too early: tiles leave out points.
    private static func share(_ share: Double, _ segment: Point) -> Double? {
        let room = 0.5 / segment.length
        return share >= -room && share <= 1 + room ? min(max(share, 0), 1) : nil
    }

    /// The places where other lines come within so many units of an end of a line, or where it comes back to its end itself.
    func near(_ line: Int, atLast isLast: Bool, within room: Double) -> [(spot: Spot, far: Double)] {
        let along = along[line], whole = along[along.count - 1]
        return near(lines[line][isLast ? along.count - 1 : 0], within: room) { other, segment in
            other != line || (isLast ? whole - along[segment + 1] : along[segment]) > 4 * room
        }
    }

    /// The nearest place of each line that comes within so many units of a point.
    func near(_ point: Point, within room: Double, where counts: (_ line: Int, _ segment: Int) -> Bool = { _, _ in true }) -> [(spot: Spot, far: Double)] {
        var best: [Int: (spot: Spot, far: Double)] = [:]
        Self.each(from: point - room, to: point + room) { cell in
            for (line, segment) in cells[cell] ?? [] where counts(line, segment) {
                let (share, at) = point.nearest(on: lines[line][segment], lines[line][segment + 1]), far = (at - point).length
                if far <= room, far < best[line]?.far ?? .infinity {
                    best[line] = (Spot(line: line, segment: segment, share: share, point: at), far)
                }
            }
        }
        return Array(best.values)
    }

    private static func each(from low: Point, to high: Point, _ body: (SIMD2<Int32>) -> Void) {
        let low = (low / side).rounded(.down), high = (high / side).rounded(.down)
        for x in Int32(low.x)...Int32(high.x) { for y in Int32(low.y)...Int32(high.y) { body(SIMD2(x, y)) } }
    }
}

extension [Point] {
    /// The line in parts, cut at some of its places. Within a few metres of its ends there is nothing to cut.
    func cut(at spots: [Weave.Spot]) -> [[Point]] {
        let spots = spots.sorted { ($0.segment, $0.share) < ($1.segment, $1.share) }, whole = length
        var parts: [[Point]] = [], part = [self[0]], next = 0, gone = 0.0
        for segment in 1..<count {
            while next < spots.count, spots[next].segment == segment - 1 {
                // By the way along the line: it may come back to where it began.
                let point = spots[next].point, at = gone + (point - self[segment - 1]).length
                if at > Places.meet, whole - at > Places.meet {
                    part.append(point)
                    parts.append(part)
                    part = [point]
                }
                next += 1
            }
            part.append(self[segment])
            gone += (self[segment] - self[segment - 1]).length
        }
        return (parts + [part]).filter { $0.length > 0 }
    }
}

extension Point {
    /// The place on a segment that is nearest to this one.
    func nearest(on from: Point, _ to: Point) -> (share: Double, point: Point) {
        let along = to - from, square = (along * along).sum()
        let share = square > 0 ? Swift.min(Swift.max(((self - from) * along).sum() / square, 0), 1) : 0
        return (share, from + along * share)
    }
}

/// Points that lie within a few units of each other are one place: a pixel of a tile is a quarter of a unit, and the tiles
/// leave out points, and with them many a fork.
struct Places {
    /// Units.
    static let meet = 2.0
    private(set) var points: [Point] = []
    private var index: [SIMD2<Int32>: [Int]] = [:]

    /// The number of the place at a point, a new one where there is none yet.
    mutating func place(_ point: Point) -> Int {
        let cell = (point / Self.meet).rounded(.down), (x, y) = (Int32(cell.x), Int32(cell.y))
        for x in x - 1...x + 1 {
            for y in y - 1...y + 1 {
                if let near = index[SIMD2(x, y)]?.first(where: { (points[$0] - point).length < Self.meet }) { return near }
            }
        }
        points.append(point)
        index[SIMD2(x, y), default: []].append(points.count - 1)
        return points.count - 1
    }
}
