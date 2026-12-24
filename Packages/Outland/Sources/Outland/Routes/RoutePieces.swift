import AppSources
import Foundation
import WatchLink

/// Something on the way: a turn or a marked place.
struct Cue {
    /// With the numbers the watch knows them by.
    enum Kind: UInt8 {
        case straight = 1, slightLeft, left, sharpLeft, slightRight, right, sharpRight, turnBack
        case place = 20, summit, water, food, shelter, camp, danger

        var isTurn: Bool { rawValue < Kind.place.rawValue }

        init(_ kind: Route.Waypoint.Kind?) {
            self = switch kind {
            case .straight?: .straight
            case .slightLeft?: .slightLeft
            case .left?: .left
            case .sharpLeft?: .sharpLeft
            case .slightRight?: .slightRight
            case .right?: .right
            case .sharpRight?: .sharpRight
            case .turnBack?: .turnBack
            case .summit?: .summit
            case .water?: .water
            case .food?: .food
            case .shelter?: .shelter
            case .camp?: .camp
            case .danger?: .danger
            case nil: .place
            }
        }
    }

    var kind: Kind
    /// Metres from the start.
    var at: Double
    var place: Point
    var name: String
}

/// The bytes of a route for the watch: piece 0 says what it is like, the others are its line.
struct RoutePieces: Sendable {
    /// No piece may be larger, so that each fits into one answer.
    static let largest = 4900

    let pieces: [Data]
    /// Made from the content: eight hex digits.
    let id: String
    /// The corners of the box around the line, in z16 units.
    let low: Point, high: Point

    static func id(of pieces: [Data]) -> String {
        var all = Data()
        for piece in pieces { all += piece }
        return hex(SHA256Sum.of(all))
    }

    /// The first four bytes, as the watch names things.
    static func hex(_ bytes: [UInt8]) -> String { bytes.prefix(4).map { String(format: "%02x", $0) }.joined() }

    /// Whether the file has turns of its own; then none are looked for.
    static func hasTurns(_ route: Route) -> Bool { route.waypoints.contains { Cue.Kind($0.kind).isTurn } }

    /// Nil for a route of fewer than two different points. `tile`: the content of a tile of the maps.
    init?(_ route: Route, tile: (Tile) -> Data?) {
        let spots = RouteLine.spots(of: route.points)
        guard let line = RouteLine(spots) else { return nil }
        var cues = Self.cues(route.waypoints, along: line)
        if !Self.hasTurns(route) {
            cues += Junctions.turns(along: line, tile: tile).map {
                Cue(kind: $0.kind, at: $0.at, place: line.point(at: $0.at), name: "")
            }
        }
        // In the order along the line, and as they came where two are at the same place.
        cues = cues.enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element)

        let lines = line.pieces.map { Self.bytes(line.points[$0]) }
        pieces = [Self.summary(route.name, spots, line, cues)] + lines
        id = Self.id(of: pieces)
        low = line.points.reduce(line.points[0], pointwiseMin)
        high = line.points.reduce(line.points[0], pointwiseMax)
    }

    /// The waypoints that are near the line, each at its place along it.
    private static func cues(_ waypoints: [Route.Waypoint], along line: RouteLine) -> [Cue] {
        var cues: [Cue] = [], reached = 0.0
        for waypoint in waypoints where waypoint.latitude.isFinite && waypoint.longitude.isFinite {
            let longitude = abs(waypoint.longitude) > 180 ? waypoint.longitude.remainder(dividingBy: 360) : waypoint.longitude
            let place = MapPlace(latitude: waypoint.latitude, longitude: longitude).point.rounded(.toNearestOrAwayFromZero)
            let passes = line.passes(near: place, within: 150)
            guard let nearest = passes.min(by: { $0.off < $1.off }) else { continue }
            let kind = Cue.Kind(waypoint.kind)
            var pass = passes.first { $0.off <= nearest.off + 1 } ?? nearest
            if kind.isTurn {
                // Those of a file come in the order of the way: where the line passes twice, not one before the last.
                pass = passes.first { $0.at >= reached && $0.off <= nearest.off + 20 } ?? nearest
                reached = pass.at
            }
            cues.append(Cue(kind: kind, at: pass.at, place: kind.isTurn ? line.point(at: pass.at) : place, name: waypoint.name))
        }
        return cues
    }

    /// Piece 0.
    private static func summary(_ name: String, _ spots: [RouteLine.Spot], _ line: RouteLine, _ cues: [Cue]) -> Data {
        var head: [UInt8] = []
        head.append(big: number(line.length))
        let (up, down) = climb(spots)
        head.append(big: up)
        head.append(big: down)
        append(name, most: 40, to: &head)
        head.append(UInt8(line.pieces.count))
        for piece in line.pieces {
            var (low, high) = (line.points[piece.lowerBound], line.points[piece.lowerBound])
            for point in line.points[piece] { (low, high) = (pointwiseMin(low, point), pointwiseMax(high, point)) }
            head.append(big: number(low.x))
            head.append(big: number(low.y))
            head.append(big: UInt16(high.x - low.x))
            head.append(big: UInt16(high.y - low.y))
            head.append(big: number(line.metres[piece.lowerBound]))
        }
        let heights = heights(spots)
        var tail: [UInt8] = [UInt8(heights.count)]
        for height in heights { tail.append(big: height) }

        let written = cues.map { cue in
            var bytes: [UInt8] = [cue.kind.rawValue]
            bytes.append(big: number(cue.at))
            bytes.append(big: number(cue.place.x))
            bytes.append(big: number(cue.place.y))
            append(cue.name, most: 24, to: &bytes)
            return bytes
        }
        let kept = fitting(cues, written, room: largest - head.count - tail.count - 1)
        var out = head
        out.append(UInt8(kept.count))
        for index in kept { out += written[index] }
        return Data(out + tail)
    }

    /// The cues that fit: places go before turns, unnamed before named, spread along the way.
    private static func fitting(_ cues: [Cue], _ written: [[UInt8]], room: Int) -> [Int] {
        var size = written.reduce(0) { $0 + $1.count }, count = written.count
        guard size > room || count > 255 else { return Array(written.indices) }
        func rank(_ cue: Cue) -> Int {
            switch (cue.kind.isTurn, cue.name.isEmpty) {
            case (false, true): 0
            case (false, false): cue.kind == .place ? 1 : 2
            case (true, true): cue.kind == .straight ? 3 : 4
            case (true, false): 5
            }
        }
        // Steps of the golden ratio pick from all along the way.
        let order = cues.indices.map { (rank: rank(cues[$0]), spread: (Double($0) * 0.618_033_988_75).truncatingRemainder(dividingBy: 1), index: $0) }
            .sorted { ($0.rank, $0.spread) < ($1.rank, $1.spread) }
        var out = Set<Int>()
        for entry in order where size > room || count > 255 {
            out.insert(entry.index)
            size -= written[entry.index].count
            count -= 1
        }
        return written.indices.filter { !out.contains($0) }
    }

    /// A piece of the line.
    private static func bytes(_ points: ArraySlice<Point>) -> Data {
        var out: [UInt8] = []
        out.reserveCapacity(4 + points.count * 4)
        guard var before = points.first else { return Data() }
        out.append(big: number(before.x))
        out.append(big: number(before.y))
        for point in points.dropFirst() {
            out.append(big: Int16(clamping: Int(point.x - before.x)))
            out.append(big: Int16(clamping: Int(point.y - before.y)))
            before = point
        }
        return Data(out)
    }

    /// Metres up and down.
    private static func climb(_ spots: [RouteLine.Spot]) -> (UInt16, UInt16) {
        var points = spots.compactMap { spot in spot.height.map { Route.Point(latitude: 0, longitude: 0, height: $0) } }
        func climbed() -> UInt16 { UInt16(min((Route(name: "", points: points).ascent() ?? 0).rounded(), 65_535)) }
        let up = climbed()
        points.reverse()
        return (up, climbed())
    }

    /// About one per 100 m, evenly spaced from start to end; none when the route has none.
    private static func heights(_ spots: [RouteLine.Spot]) -> [Int16] {
        var along = 0.0, known: [(at: Double, height: Double)] = []
        for (index, spot) in spots.enumerated() {
            if index > 0 { along += (spot.at - spots[index - 1].at).length * RouteLine.unit(at: spot.at.y) }
            if let height = spot.height { known.append((along, height)) }
        }
        guard !known.isEmpty else { return [] }
        let count = Int(min(max((along / 100).rounded() + 1, 2), 100))
        var next = 0
        return (0..<count).map { index in
            let at = along * Double(index) / Double(count - 1)
            while next < known.count, known[next].at < at { next += 1 }
            let after = known[min(next, known.count - 1)], before = known[max(next - 1, 0)]
            let span = after.at - before.at
            let share = span > 0 ? min(max((at - before.at) / span, 0), 1) : 0
            return Int16(clamping: Int((before.height + (after.height - before.height) * share).rounded()))
        }
    }

    private static func number(_ value: Double) -> UInt32 { UInt32(min(max(value.rounded(), 0), 4_294_967_295)) }

    /// Its length and the text, cut at whole characters.
    private static func append(_ text: String, most: Int, to out: inout [UInt8]) {
        var kept: [UInt8] = []
        for character in text {
            let bytes = character.utf8
            if kept.count + bytes.count > most { break }
            kept += bytes
        }
        out.append(UInt8(kept.count))
        out += kept
    }
}
