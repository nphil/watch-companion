import Foundation
import Outland
import WatchLink

/// All ways of a piece of land as one net, to find round trips in it.
///
/// From a start the best way to every place is known (Dijkstra). A stretch that belongs to none of them joins the ends of
/// two, and closes a round: out on one good way, back on another.
struct Rounds: Sendable {
    /// What the search looks at again and again of a stretch, whose line and name are in `stretches`.
    private struct Edge: Sendable {
        var from: Int, to: Int
        var length: Double, cost: Double
        var isRoad: Bool, isStep: Bool, isTrail: Bool
        func other(_ place: Int) -> Int { place == from ? to : from }
    }

    /// Metres around a place in which a trip may begin, and so many starts.
    private static let nearby = 5000.0, mostStarts = 12
    /// Tiles for one search, about 30 km across in the south of the United States: the nearest ones.
    private static let mostTiles = 240
    /// Units around a car park in which the trail begins, about 300 m, and between two starts.
    private static let walk = 150.0, apart = 250.0

    private var places: [Point] = []
    private var edges: [Edge] = [], stretches: [WayNet.Stretch] = []
    /// The edges at every place, one place after the other, and where those of each begin.
    private var doors: [Int] = [], firsts: [Int] = []
    private var parking: [Point] = []

    static func find(near place: MapPlace, _ metres: ClosedRange<Double>, over ways: WayFinder, _ heard: ([Loop]) -> Void) async throws {
        let point = place.point, unit = place.unitsPerMetre, room = (metres.upperBound / 2 + nearby) * unit
        func far(_ tile: Tile) -> Double {
            let low = Point(Double(tile.x), Double(tile.y)) * OpenMap.edge
            return pointwiseMax(pointwiseMax(low - point, point - low - OpenMap.edge), Point(0, 0)).length
        }
        let land = WayFinder.tiles(around: point, room).filter { far($0) < room }.sorted { far($0) < far($1) }.prefix(mostTiles)
        let (nets, trouble) = await ways.nets(of: Array(land))
        if nets.isEmpty, let trouble { throw trouble }
        let rounds = Rounds(nets)
        var found: [Round] = []
        for start in rounds.starts(near: point, within: nearby * unit) {
            try Task.checkCancellation()
            let more = rounds.rounds(from: start, metres.lowerBound * unit...metres.upperBound * unit)
            for round in more where !found.contains(where: { $0.walked.share(of: round.line) > Self.alike }) { found.append(round) }
            heard(found.sorted { $0.worth > $1.worth }.map(\.loop))
            await Task.yield()
        }
        guard found.isEmpty else { return }
        // Nobody can say that there is none when a part of the land is missing.
        if let trouble { throw trouble }
        heard([])
    }

    init(_ nets: [WayNet]) {
        var rims = Places(), numbers: [Int] = []
        for net in nets {
            let own = net.places.indices.map { place -> Int in
                // At the edge of a tile it is a place of the next one, too.
                let rim = net.rims.contains(place) ? rims.place(net.places[place]) : nil
                if let rim, rim < numbers.count { return numbers[rim] }
                places.append(net.places[place])
                if rim != nil { numbers.append(places.count - 1) }
                return places.count - 1
            }
            for stretch in net.stretches where !stretch.isClosed {
                edges.append(Edge(from: own[stretch.from], to: own[stretch.to], length: stretch.length, cost: stretch.isStep ? stretch.length * 10 + 30 : stretch.length * stretch.dislike,
                                  isRoad: stretch.isRoad, isStep: stretch.isStep, isTrail: stretch.trail != nil))
                stretches.append(stretch)
            }
            parking += net.parking
        }
        firsts = [Int](repeating: 0, count: places.count + 1)
        for edge in edges { for place in [edge.from, edge.to] { firsts[place + 1] += 1 } }
        for place in places.indices { firsts[place + 1] += firsts[place] }
        doors = [Int](repeating: 0, count: 2 * edges.count)
        var next = firsts
        for (index, edge) in edges.enumerated() {
            for place in [edge.from, edge.to] {
                doors[next[place]] = index
                next[place] += 1
            }
        }
    }

    private func doors(at place: Int) -> ArraySlice<Int> { doors[firsts[place]..<firsts[place + 1]] }

    /// Where a trail begins: at a car park, and where it leaves a road. The place itself first if a trail is there, then the
    /// nearest ones.
    private func starts(near point: Point, within room: Double) -> [Int] {
        func far(_ place: Int) -> Double { (places[place] - point).length }
        let trail = places.indices.filter { place in far(place) < room + Self.walk && doors(at: place).contains { !edges[$0].isRoad && !edges[$0].isStep } }
        var heads = trail.filter { place in
            far(place) < room && doors(at: place).contains { edges[$0].isRoad } && doors(at: place).contains { edges[$0].isTrail && !edges[$0].isRoad }
        }.map { (rank: far($0) + 200, place: $0 as Int?, point: places[$0]) }
        heads += parking.map { (rank: ($0 - point).length, place: nil, point: $0) }.filter { $0.rank < room }
        if let here = trail.min(by: { far($0) < far($1) }), far(here) < 50 { heads.append((0, here, places[here])) }
        var starts: [Int] = []
        for head in heads.sorted(by: { ($0.rank, $0.point.x, $0.point.y) < ($1.rank, $1.point.x, $1.point.y) }) {
            guard starts.count < Self.mostStarts else { break }
            guard starts.allSatisfy({ (places[$0] - head.point).length > Self.apart }) else { continue }
            guard let place = head.place ?? trail.min(by: { (places[$0] - head.point).length < (places[$1] - head.point).length }),
                  (places[place] - head.point).length < Self.walk, starts.allSatisfy({ (places[$0] - places[place]).length > Self.apart }) else { continue }
            starts.append(place)
        }
        return starts
    }

    // MARK: Rounds from one start

    /// Two that share more than this are one.
    private static let alike = 0.6
    /// So much of it at most on the same way twice, and on roads; so much at least on trails with a name.
    private static let mostTwice = 0.25, mostRoads = 0.35, leastTrails = 0.4
    /// So many from one start.
    private static let most = 6

    struct Round {
        var loop: Loop
        var line: [Point]
        var walked: Walked
        /// 1: nothing but trails, no metre twice.
        var worth: Double
    }

    private func rounds(from start: Int, _ lengths: ClosedRange<Double>) -> [Round] {
        /// What lies behind oneself on the best way to a place.
        struct Reached { var cost = Double.infinity, length = 0.0, roads = 0.0, trails = 0.0, edge = -1 }
        var reached = [Reached](repeating: Reached(), count: places.count), open = Cheapest<(place: Int, cost: Double)>()
        reached[start].cost = 0
        open.add((start, 0), 0)
        while let (place, cost) = open.next(), cost < lengths.upperBound {
            guard cost == reached[place].cost else { continue }
            for index in doors(at: place) {
                let edge = edges[index], next = edge.other(place), far = cost + edge.cost
                guard far < reached[next].cost else { continue }
                reached[next] = Reached(cost: far, length: reached[place].length + edge.length, roads: reached[place].roads + (edge.isRoad ? edge.length : 0),
                                      trails: reached[place].trails + (edge.isTrail ? edge.length : 0), edge: index)
                open.add((next, far), far)
            }
        }
        func back(_ place: Int) -> Int { edges[reached[place].edge].other(place) }
        var closings: [(edge: Int, stem: Double, worth: Double)] = []
        for (index, edge) in edges.enumerated() where reached[edge.from].cost < .infinity && reached[edge.to].cost < .infinity {
            let one = reached[edge.from], other = reached[edge.to], length = one.length + other.length + edge.length
            guard one.edge != index, other.edge != index, lengths.contains(length) else { continue }
            let roads = one.roads + other.roads + (edge.isRoad ? edge.length : 0), trails = one.trails + other.trails + (edge.isTrail ? edge.length : 0)
            guard roads < Self.mostRoads * length, trails > Self.leastTrails * length else { continue }
            // Where the two ways part.
            var (a, b) = (edge.from, edge.to)
            while a != b { if reached[a].cost > reached[b].cost { a = back(a) } else { b = back(b) } }
            let stem = reached[a].length
            guard stem < Self.mostTwice * length else { continue }
            closings.append((index, stem, (trails + 0.5 * (length - roads - trails) - stem) / length))
        }
        func way(to place: Int) -> [Int] {
            var way: [Int] = [], place = place
            while place != start {
                way.append(reached[place].edge)
                place = back(place)
            }
            return way.reversed()
        }
        var rounds: [Round] = [], known: [Set<Int>] = []
        for closing in closings.sorted(by: { ($0.worth, $1.edge) > ($1.worth, $0.edge) }) where rounds.count < Self.most && !Task.isCancelled {
            let edge = edges[closing.edge], out = way(to: edge.from) + [closing.edge], home = way(to: edge.to), all = out + home
            // Most are nearly one that is there already, and the stretches say so sooner than the lines.
            let length = all.reduce(0) { $0 + edges[$1].length }
            guard !known.contains(where: { round in all.reduce(0) { $0 + (round.contains($1) ? edges[$1].length : 0) } > Self.alike * length }) else { continue }
            let outward = line(out, from: start), homeward = line(home, from: start), whole = outward + homeward.reversed().dropFirst()
            guard !rounds.contains(where: { $0.walked.share(of: whole) > Self.alike }) else { continue }
            // Back beside the way out, on the other bank of a stream, is no round either.
            let twice = Walked([outward], side: 12).share(of: homeward) * homeward.length
            guard twice < Self.mostTwice * whole.length else { continue }
            rounds.append(round(whole, over: out + home.reversed(), twice: twice, worth: closing.worth - max(twice - closing.stem, 0) / whole.length))
            known.append(Set(all))
        }
        return rounds
    }

    private func line(_ way: [Int], from start: Int) -> [Point] {
        var line: [Point] = [], place = start
        for index in way {
            let edge = edges[index], stretch = stretches[index]
            line += stretch.line(from: place == edge.from ? stretch.from : stretch.to).dropFirst(line.isEmpty ? 0 : 1)
            place = edges[index].other(place)
        }
        return line.isEmpty ? [places[start]] : line
    }

    private func round(_ line: [Point], over way: [Int], twice: Double, worth: Double) -> Round {
        // Always around the same way.
        let turns = zip(line, line.dropFirst()).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y } > 0
        var line = turns ? line : line.reversed()
        // The tiles on both sides of an edge may differ by a metre there.
        line[line.count - 1] = line[0]
        let way = turns ? way : way.reversed()
        var names: [(name: String, length: Double)] = [], roads = 0.0
        for index in way {
            let stretch = stretches[index]
            if stretch.isRoad { roads += stretch.length }
            guard let name = stretch.trail else { continue }
            if let at = names.firstIndex(where: { $0.name.letters == name.letters }) { names[at].length += stretch.length } else { names.append((name, stretch.length)) }
        }
        let length = line.length, start = MapPlace(line[0]), unit = start.unitsPerMetre
        // Where it begins and three places on the way, to about 100 m.
        let cells = [0, 0.25, 0.5, 0.75].map { MapPlace(line.point(at: length * $0)) }.map { "\(Int(($0.latitude * 1000).rounded())),\(Int(($0.longitude * 1000).rounded()))" }
        let loop = Loop(id: "loop@" + cells.joined(separator: "|"), line: line.map { MapPlace($0) },
                        trails: names.filter { $0.length > 0.12 * length && $0.name.contains(where: \.isLetter) }.map(\.name), roads: roads / unit, repeated: twice / unit)
        return Round(loop: loop, line: line, walked: Walked([line]), worth: worth)
    }
}
