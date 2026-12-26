import Foundation

/// Which saved route a walk followed, by line: at least 60 % of the walked way within 60 m of it, or at least 60 % of
/// it walked. Which way round does not matter.
public enum TrailMatch {
    static let near = 60.0, enough = 0.6, step = 25.0

    public struct Candidate: Sendable {
        public var id: String
        public var name: String
        public var line: [Place]

        public init(id: String, name: String, line: [Place]) { (self.id, self.name, self.line) = (id, name, line) }
    }

    /// A place of the walk, and when (minutes).
    public struct Step: Sendable {
        public var place: Place
        public var minute: Double

        public init(place: Place, minute: Double) { (self.place, self.minute) = (place, minute) }
    }

    public struct Found: Equatable, Sendable {
        public var id: String
        /// Share of the route that was walked, 0 to 1.
        public var covered: Double
        /// Share of the walk that was on it.
        public var onRoute: Double
        /// The farthest the walk got from it, metres.
        public var farthest: Double
        /// How long it was off it.
        public var secondsOff: Double

        /// All of it, as far as 60 m of give can tell.
        public var isAll: Bool { covered >= 0.97 }
    }

    /// Whether the boxes around both come near each other: a cheap test before a whole line is read. `sketch` may leave
    /// out most points of the line.
    public static func couldBe(_ walk: [Step], _ sketch: [Place]) -> Bool {
        guard let a = Box(walk.map(\.place)), let b = Box(sketch) else { return false }
        // Half a kilometre of room for what a sketch leaves out.
        let room = 0.005
        return a.south - room < b.north && b.south - room < a.north
            && a.west - room * 2 < b.east && b.west - room * 2 < a.east
    }

    /// The best fitting candidate, nil when none fits. One named like the walk (`name`) wins over the others.
    public static func best(_ walk: [Step], name: String?, among candidates: [Candidate]) -> Found? {
        guard walk.count > 1 else { return nil }
        let flat = FlatPlace(walk[0].place)
        let way = walk.map { flat.point($0.place) }
        let wayGrid = Grid(way)
        let wayPoints = Self.every(step, along: way)
        var best: (found: Found, isNamed: Bool, score: Double, grid: Grid)?
        for candidate in candidates where candidate.line.count > 1 {
            let line = candidate.line.map(flat.point)
            let grid = Grid(line)
            let on = Double(wayPoints.count { grid.isNear($0) }) / Double(wayPoints.count)
            let points = Self.every(step, along: line)
            let covered = Double(points.count { wayGrid.isNear($0) }) / Double(points.count)
            guard on >= enough || covered >= enough else { continue }
            let isNamed = name.map { !$0.isEmpty && $0 == candidate.name } ?? false
            let score = on + covered
            if let best, best.isNamed != isNamed ? best.isNamed : best.score >= score { continue }
            best = (Found(id: candidate.id, covered: covered, onRoute: on, farthest: 0, secondsOff: 0), isNamed, score, grid)
        }
        guard let best else { return nil }
        var found = best.found
        let grid = best.grid
        var wasOff = false
        for (i, point) in way.enumerated() {
            let isOff = !grid.isNear(point)
            if isOff { found.farthest = max(found.farthest, grid.distance(point)) }
            if i > 0 {
                let seconds = max(walk[i].minute - walk[i - 1].minute, 0) * 60
                found.secondsOff += seconds * ((isOff ? 0.5 : 0) + (wasOff ? 0.5 : 0))
            }
            wasOff = isOff
        }
        return found
    }

    /// Points evenly along a line, its ends among them.
    private static func every(_ step: Double, along line: [(x: Double, y: Double)]) -> [(x: Double, y: Double)] {
        var out = [line[0]]
        var carried = 0.0
        for (a, b) in zip(line, line.dropFirst()) {
            let length = hypot(b.x - a.x, b.y - a.y)
            var at = step - carried
            while at <= length {
                out.append((a.x + (b.x - a.x) * at / length, a.y + (b.y - a.y) * at / length))
                at += step
            }
            carried = length - (at - step)
        }
        out.append(line[line.count - 1])
        return out
    }

    /// The pieces of a line by where they are, so that "is this near" looks at a few of them.
    private struct Grid {
        private let line: [(x: Double, y: Double)]
        private var cells: [Int: [Int32]] = [:]
        private static let size = 2 * near

        init(_ line: [(x: Double, y: Double)]) {
            self.line = line
            for i in 1..<line.count {
                let a = line[i - 1], b = line[i]
                let across = Self.cell(min(a.x, b.x) - near)...Self.cell(max(a.x, b.x) + near)
                let up = Self.cell(min(a.y, b.y) - near)...Self.cell(max(a.y, b.y) + near)
                for x in across { for y in up { cells[Self.key(x, y), default: []].append(Int32(i)) } }
            }
        }

        private static func cell(_ value: Double) -> Int { Int((value / size).rounded(.down)) }
        private static func key(_ x: Int, _ y: Int) -> Int { x &* 1_000_003 &+ y }

        func isNear(_ point: (x: Double, y: Double)) -> Bool {
            guard let pieces = cells[Self.key(Self.cell(point.x), Self.cell(point.y))] else { return false }
            return pieces.contains { squared(point, Int($0)) <= near * near }
        }

        /// To the nearest piece, looked for among all of them: only for what is off the line.
        func distance(_ point: (x: Double, y: Double)) -> Double {
            (1..<line.count).reduce(Double.infinity) { min($0, squared(point, $1)) }.squareRoot()
        }

        private func squared(_ point: (x: Double, y: Double), _ i: Int) -> Double {
            let a = line[i - 1], b = line[i]
            let dx = b.x - a.x, dy = b.y - a.y, square = dx * dx + dy * dy
            let along = square > 0 ? min(max(((point.x - a.x) * dx + (point.y - a.y) * dy) / square, 0), 1) : 0
            let x = a.x + dx * along - point.x, y = a.y + dy * along - point.y
            return x * x + y * y
        }
    }

    private struct Box {
        var south, north, west, east: Double

        init?(_ places: [Place]) {
            guard let first = places.first else { return nil }
            (south, north, west, east) = (first.latitude, first.latitude, first.longitude, first.longitude)
            for place in places.dropFirst() {
                (south, north) = (min(south, place.latitude), max(north, place.latitude))
                (west, east) = (min(west, place.longitude), max(east, place.longitude))
            }
        }
    }
}
