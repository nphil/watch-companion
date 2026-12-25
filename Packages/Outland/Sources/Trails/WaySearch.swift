import Foundation
import Outland
import WatchLink

/// One search for a way: always on from the place that promises most, by what it has cost to get there and what is left at
/// least (A*). It stops where it needs a tile and goes on when it has got it.
struct WaySearch {
    /// Units around a place, about 500 m, in which a way counts as near.
    static let reach = 260.0

    /// A place in one of the nets.
    private struct Spot: Hashable { var net: Int, place: Int }

    /// Where one gets from a touched place onto a way, or from the way to the place.
    private struct Door {
        var net: Int, stretch: Int
        var segment: Int, share: Double
        var point: Point
        /// Units between the two.
        var off: Double
        var isOnWay: Bool { off <= Places.meet }
        var cost: Double { isOnWay ? off : WaySearch.cost(straight: off) }
    }

    /// How a spot was reached.
    private enum Step { case door(Int), stretch(Int, from: Spot), nextTile(from: Spot) }

    private struct Part {
        var line: [Point]
        var isStraight = false, isClosed = false
        var reversed: Part { Part(line: line.reversed(), isStraight: isStraight, isClosed: isClosed) }
    }

    private let from: Point, to: Point, walked: Walked
    private var numbers: [Tile: Int] = [:], tiles: [Tile] = []
    /// Nil for a tile that cannot be had.
    private var nets: [WayNet?] = []
    private var trouble: (any Error)?
    /// One of those is right between the two places.
    private var isBlind = false
    /// What it costs to get to each place, as far as known, and the step that leads there.
    private var far: [[Double]] = [], steps: [[Step?]] = []
    private var open = Cheapest<(spot: Spot, far: Double)>()
    private var starts: [Door] = [], ends: [Door] = [], leaving: [Spot: [Int]] = [:]
    /// The best way so far, and what a better one may cost at most. Without parts it is the straight line.
    private var best: (cost: Double, parts: [Part])

    init(_ from: Point, _ to: Point, _ walked: Walked, for most: Double? = nil) {
        (self.from, self.to, self.walked) = (from, to, walked)
        // Around the mountain is better than straight over it, but not at any price; back the same way always is.
        best = ((most ?? 8 * (to - from).length + 4000) * (walked.isEmpty ? 1 : 1 + Walked.dislike), [])
    }

    /// Nobody can say what is there: a river, a fence, a cliff.
    private static func cost(straight units: Double) -> Double { units * 10 + 30 }

    // MARK: Tiles

    var count: Int { nets.count }

    func knows(_ tile: Tile) -> Bool { numbers[tile] != nil }

    /// Nil: it is not wanted any more.
    mutating func add(_ tile: Tile, _ result: Result<WayNet, any Error>?) {
        guard numbers[tile] == nil else { return }
        numbers[tile] = nets.count
        tiles.append(tile)
        if case .failure(let error)? = result {
            trouble = error
            if around(tile) <= (to - from).length * 1.01 { isBlind = true }
        }
        let net = try? result?.get()
        nets.append(net)
        far.append([Double](repeating: .infinity, count: net?.places.count ?? 0))
        steps.append([Step?](repeating: nil, count: net?.places.count ?? 0))
    }

    /// Whether a way over a tile could still be the best one.
    func isInReach(_ tile: Tile) -> Bool { around(tile) < best.cost }

    /// Units from the one place to the other by way of a tile, at least.
    private func around(_ tile: Tile) -> Double {
        let low = Point(Double(tile.x), Double(tile.y)) * OpenMap.edge
        func off(_ point: Point) -> Double { pointwiseMax(pointwiseMax(low - point, point - low - OpenMap.edge), Point(0, 0)).length }
        return off(from) + off(to)
    }

    /// Where a way goes on in other tiles, those among them that nobody has read.
    private func next(from spot: Spot) -> [Tile] {
        guard let net = nets[spot.net], net.rims.contains(spot.place) else { return [] }
        let tile = tiles[spot.net]
        return net.neighbours(of: spot.place).map { Tile(z: tile.z, x: tile.x + $0.x, y: tile.y + $0.y) }.filter(\.isOnMap)
    }

    /// The same place in another tile.
    private func twins(of spot: Spot, in number: Int) -> [Spot] {
        guard let net = nets[number], let point = nets[spot.net]?.places[spot.place] else { return [] }
        return net.rims.filter { (net.places[$0] - point).length < Places.meet }.map { Spot(net: number, place: $0) }
    }

    // MARK: Searching

    /// With the tiles around both places.
    mutating func begin() {
        (starts, ends) = (doors(at: from), doors(at: to))
        // Who touched no way may mean to go straight there.
        if starts.first?.isOnWay != true || ends.first?.isOnWay != true { best.cost = Self.cost(straight: (to - from).length) }
        for (index, door) in ends.enumerated() {
            for place in placesAround(door) { leaving[Spot(net: door.net, place: place), default: []].append(index) }
        }
        for (index, door) in starts.enumerated() {
            for place in placesAround(door) {
                reach(Spot(net: door.net, place: place), door.cost + cost(door, line(door, to: place)), .door(index))
            }
            for end in ends where end.net == door.net && end.stretch == door.stretch {
                let line = line(door, to: end), cost = door.cost + cost(door, line) + end.cost
                if cost < best.cost { best = (cost, off(door, from) + [part(door, line)] + off(end, to).map(\.reversed)) }
            }
        }
        if isCutOff { open = Cheapest() }
    }

    /// All ways around the end are known to their last, and none of them comes to the start: an island, or a path that no
    /// other one leads to. Without this, the whole country would be read to find out.
    private var isCutOff: Bool {
        let goals = Set(starts.flatMap { door in placesAround(door).map { Spot(net: door.net, place: $0) } })
        var seen = Set(leaving.keys), left = Array(seen)
        func visit(_ spot: Spot) { if seen.insert(spot).inserted { left.append(spot) } }
        while let spot = left.popLast() {
            guard seen.count < 3000, !goals.contains(spot), let net = nets[spot.net] else { return false }
            for index in net.doors[spot.place] { visit(Spot(net: spot.net, place: net.stretches[index].other(spot.place))) }
            for tile in next(from: spot) {
                guard let number = numbers[tile], nets[number] != nil else { return false }
                twins(of: spot, in: number).forEach(visit)
            }
        }
        return true
    }

    /// Goes on until the best way is found (nil) or nobody wants it any more, or until it needs a tile.
    mutating func goOn() -> Tile? {
        var tries = 0
        while let least = open.least, least < best.cost, let (spot, far) = open.next() {
            tries += 1
            if tries % 4096 == 0, Task.isCancelled { return nil }
            guard far == self.far[spot.net][spot.place], let net = nets[spot.net] else { continue }
            let next = next(from: spot)
            if let missing = next.first(where: { !knows($0) }) {
                open.add((spot, far), least)
                return missing
            }
            for number in next.compactMap({ numbers[$0] }) {
                for twin in twins(of: spot, in: number) { reach(twin, far, .nextTile(from: spot)) }
            }
            for index in leaving[spot] ?? [] {
                let door = ends[index], line = line(door, to: spot.place), cost = far + cost(door, line) + door.cost
                if cost < best.cost { best = (cost, parts(to: spot) + [part(door, line).reversed] + off(door, to).map(\.reversed)) }
            }
            for index in net.doors[spot.place] {
                let stretch = net.stretches[index], next = Spot(net: spot.net, place: stretch.other(spot.place))
                // Most lead back, or to where one can be for less: no need to look closely.
                guard far + stretch.length * stretch.dislike < self.far[next.net][next.place] else { continue }
                reach(next, far + cost(stretch, stretch.line), .stretch(index, from: spot))
            }
        }
        return nil
    }

    private mutating func reach(_ spot: Spot, _ cost: Double, _ step: Step) {
        guard cost < far[spot.net][spot.place], let point = nets[spot.net]?.places[spot.place] else { return }
        far[spot.net][spot.place] = cost
        steps[spot.net][spot.place] = step
        open.add((spot, cost), cost + (to - point).length)
    }

    private func cost(_ stretch: WayNet.Stretch, _ line: [Point]) -> Double {
        (stretch.isStep ? Self.cost(straight: line.length) : line.length * stretch.dislike) * (1 + Walked.dislike * walked.share(of: line))
    }

    // MARK: On and off the ways

    /// Where one could get onto a way near a place, the nearest first.
    private func doors(at point: Point) -> [Door] {
        var doors: [Door] = []
        for (number, net) in nets.enumerated() {
            for (index, stretch) in (net?.stretches ?? []).enumerated() where !stretch.isStep {
                let near = stretch.line.nearest(to: point)
                guard near.far <= Self.reach else { continue }
                doors.append(Door(net: number, stretch: index, segment: near.segment, share: near.share, point: near.point, off: near.far))
            }
        }
        doors.sort { $0.off < $1.off }
        guard let nearest = doors.first else { return [] }
        // On a way there is no question which one; beside it, the nearest may lie on the other side of a river.
        let most = nearest.isOnWay ? Places.meet : nearest.off * 1.5 + 25
        return Array(doors.prefix { $0.off <= most }.prefix(12))
    }

    private func stretch(_ door: Door) -> WayNet.Stretch { nets[door.net]!.stretches[door.stretch] }

    private func placesAround(_ door: Door) -> Set<Int> { [stretch(door).from, stretch(door).to] }

    private func cost(_ door: Door, _ line: [Point]) -> Double { cost(stretch(door), line) }

    private func part(_ door: Door, _ line: [Point]) -> Part { Part(line: line, isClosed: stretch(door).isClosed) }

    /// From a place to the way beside it. Nothing when it is on the way.
    private func off(_ door: Door, _ place: Point) -> [Part] { door.isOnWay ? [] : [Part(line: [place, door.point], isStraight: true)] }

    /// Along the way to one of its ends, around a ring the better way.
    private func line(_ door: Door, to place: Int) -> [Point] {
        let stretch = stretch(door)
        let back = [door.point] + stretch.line[...door.segment].reversed(), on = [door.point] + stretch.line[(door.segment + 1)...]
        if stretch.from == stretch.to { return cost(stretch, back) < cost(stretch, on) ? back : on }
        return place == stretch.from ? back : on
    }

    /// Along the way that both are on.
    private func line(_ door: Door, to other: Door) -> [Point] {
        guard (door.segment, door.share) <= (other.segment, other.share) else { return line(other, to: door).reversed() }
        let between = door.segment < other.segment ? Array(stretch(door).line[(door.segment + 1)...other.segment]) : []
        return [door.point] + between + [other.point]
    }

    // MARK: What was found

    private func parts(to spot: Spot) -> [Part] {
        var parts: [Part] = [], spot = spot
        while let step = steps[spot.net][spot.place], let net = nets[spot.net] {
            switch step {
            case .nextTile(let from): spot = from
            case .stretch(let index, let from):
                let stretch = net.stretches[index]
                parts.append(Part(line: stretch.line(from: from.place), isStraight: stretch.isStep, isClosed: stretch.isClosed))
                spot = from
            case .door(let index):
                parts.append(part(starts[index], line(starts[index], to: spot.place)))
                return off(starts[index], from) + parts.reversed()
            }
        }
        return parts.reversed()
    }

    /// The straight line when there is no way. Fails when a tile is missing that may show one, and when what was found leads
    /// around one that is missing right in between.
    func leg(_ start: MapPlace, _ end: MapPlace) throws -> Leg {
        if let trouble, best.parts.isEmpty || isBlind { throw trouble }
        guard !best.parts.isEmpty else { return Leg(line: [start, end], straight: [[start, end]]) }
        let parts = best.parts
        var line = [start], last = from
        for point in parts.flatMap(\.line) where (point - last).length > 0.1 && (point - to).length > 0.1 {
            line.append(MapPlace(point))
            last = point
        }
        func metres(_ part: Part) -> Double { part.line.map { MapPlace($0) }.distances().last ?? 0 }
        return Leg(line: line + [end], straight: parts.filter(\.isStraight).map { $0.line.map { MapPlace($0) } },
                   closed: parts.filter(\.isClosed).reduce(0) { $0 + metres($1) },
                   repeated: parts.filter { !$0.isStraight }.reduce(0) { $0 + metres($1) * walked.share(of: $1.line) })
    }
}

/// Hands out the cheapest first.
struct Cheapest<Item> {
    private var items: [(cost: Double, item: Item)] = []

    var least: Double? { items.first?.cost }

    mutating func add(_ item: Item, _ cost: Double) {
        items.append((cost, item))
        var at = items.count - 1
        while at > 0, items[(at - 1) / 2].cost > items[at].cost {
            items.swapAt(at, (at - 1) / 2)
            at = (at - 1) / 2
        }
    }

    mutating func next() -> Item? {
        guard let first = items.first else { return nil }
        let last = items.removeLast()
        guard !items.isEmpty else { return first.item }
        items[0] = last
        var at = 0
        while true {
            var least = at
            for child in 2 * at + 1...2 * at + 2 where child < items.count && items[child].cost < items[least].cost { least = child }
            guard least != at else { return first.item }
            items.swapAt(at, least)
            at = least
        }
    }
}
