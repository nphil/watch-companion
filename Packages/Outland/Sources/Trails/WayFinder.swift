import Foundation
import Outland
import WatchLink

extension TrailFinder: WaySource {
    public func nearestWay(to place: MapPlace, within metres: Double) async throws -> MapPlace? {
        try await wayFinder.nearest(to: place, within: metres)
    }

    public func way(from start: MapPlace, to end: MapPlace, avoiding walked: [[MapPlace]]) async throws -> Leg {
        try await wayFinder.way(from: start, to: end, avoiding: Walked(walked))
    }
}

/// Goes over the ways of the open map from place to place, and reads its tiles only as far as it has to go.
actor WayFinder {
    private let tiles: TrailTiles
    /// The nets used last, and when.
    private var known: [Tile: (net: WayNet, used: Int)] = [:]
    private var clock = 0, kept = 0
    /// The official trails that the open map lacks, as far as somebody has looked for trails: a point every 15 m or less.
    private var official: [String: (name: String, line: [Point])] = [:]

    /// Metres between two places. Nobody touches the map farther from the last touch and means a certain way.
    private static let farthest = 25_000.0
    /// Tiles for one way: the more, the farther it is.
    private static let leastTiles = 40, mostTiles = 150
    /// Stretches that are kept, about 20 MB: a whole national park, or the middle of a city.
    private static let mostKept = 100_000

    init(_ tiles: TrailTiles) { self.tiles = tiles }

    /// From now on one can go along these as well.
    func learn(_ trails: [Trail]) {
        var touched: Set<Tile> = []
        for trail in trails where official[trail.id] == nil {
            let line = trail.way.spaced(Ground.pace).places.map(\.point)
            official[trail.id] = (trail.name, line)
            for point in line { touched.formUnion(Self.tiles(around: point, 0)) }
        }
        // Those are made anew when somebody wants them.
        for tile in touched { if let old = known.removeValue(forKey: tile) { kept -= old.net.stretches.count } }
    }

    func nearest(to place: MapPlace, within metres: Double) async throws -> MapPlace? {
        let point = place.point, room = metres * place.unitsPerMetre
        var best: (rank: Double, far: Double, point: Point, net: WayNet, stretch: WayNet.Stretch)?
        for tile in Self.tiles(around: point, room) {
            let net = try await net(of: tile)
            for stretch in net.stretches where !stretch.isStep {
                let near = stretch.line.nearest(to: point)
                // Of a trail and the road beside it the trail is meant.
                let rank = near.far * min(stretch.dislike, 2)
                if near.far <= room, rank < best?.rank ?? .infinity { best = (rank, near.far, near.point, net, stretch) }
            }
        }
        guard let best else { return nil }
        let forks = [best.stretch.from, best.stretch.to].filter(best.net.isFork).map { best.net.places[$0] }
        let fork = forks.min { ($0 - point).length < ($1 - point).length }
        return MapPlace(fork.flatMap { ($0 - point).length <= best.far + room / 4 ? $0 : nil } ?? best.point)
    }

    /// Looks while others may ask for something else. `most`: what the way may cost (see `WayNet.Stretch.dislike`).
    @concurrent nonisolated func way(from start: MapPlace, to end: MapPlace, avoiding walked: Walked = Walked(), for most: Double? = nil) async throws -> Leg {
        guard start != end else { return Leg(line: [start, end]) }
        guard [start, end].distances()[1] <= Self.farthest else { throw AreaError.tooLarge }
        let from = start.point, to = end.point, hops = max(1, Int((to - from).length / OpenMap.edge * 2))
        var search = WaySearch(from, to, walked, for: most)
        // Those in between are needed most likely, so they come all at once.
        let between = (0...hops).flatMap { Self.tiles(around: from + (to - from) * (Double($0) / Double(hops)), WaySearch.reach) }
        for (tile, result) in await read(Set(between)) { search.add(tile, result) }
        search.begin()
        while let tile = search.goOn() {
            try Task.checkCancellation()
            guard search.count < min(Self.leastTiles + 8 * hops, Self.mostTiles) else {
                search.add(tile, nil)
                continue
            }
            // Where one tile is missing, those around it will be, too.
            let around = [-1, 0, 1].flatMap { x in [-1, 0, 1].map { Tile(z: tile.z, x: tile.x + x, y: tile.y + $0) } }
            for (tile, result) in await read(Set(around.filter { $0 == tile || $0.isOnMap && !search.knows($0) && search.isInReach($0) })) { search.add(tile, result) }
        }
        try Task.checkCancellation()
        return try search.leg(start, end)
    }

    // MARK: Tiles

    static func tiles(around point: Point, _ room: Double) -> [Tile] {
        let last = Point(1, 1) * Double(1 << OpenMap.zoom - 1)
        func tile(_ point: Point) -> Point { pointwiseMin(pointwiseMax((point / OpenMap.edge).rounded(.down), Point(0, 0)), last) }
        let low = tile(point - room), high = tile(point + room)
        return (Int(low.x)...Int(high.x)).flatMap { x in (Int(low.y)...Int(high.y)).map { Tile(z: OpenMap.zoom, x: x, y: $0) } }
    }

    private func net(of tile: Tile) async throws -> WayNet {
        clock += 1
        if let net = known[tile]?.net {
            known[tile]!.used = clock
            return net
        }
        let low = Point(Double(tile.x), Double(tile.y)) * OpenMap.edge
        let here = official.values.filter { $0.line.contains { all($0 .>= low) && all($0 .<= low + OpenMap.edge) } }
        let net = try await Self.read(tile, tiles, here.sorted { $0.name < $1.name })
        // Unless somebody else has read it meanwhile.
        if known.updateValue((net, clock), forKey: tile) == nil { kept += net.stretches.count }
        while kept > Self.mostKept, let (oldest, last) = known.min(by: { $0.value.used < $1.value.used }) {
            known[oldest] = nil
            kept -= last.net.stretches.count
        }
        return net
    }

    /// What can be had of them, and why the others cannot.
    nonisolated func nets(of tiles: [Tile]) async -> (nets: [WayNet], trouble: (any Error)?) {
        var nets: [WayNet] = [], trouble: (any Error)?
        for (_, result) in await read(Set(tiles)) {
            switch result {
            case .success(let net): nets.append(net)
            case .failure(let error): trouble = error
            }
        }
        return (nets, trouble)
    }

    @concurrent private static func read(_ tile: Tile, _ tiles: TrailTiles, _ official: [(name: String, line: [Point])]) async throws -> WayNet {
        let wanted = AllWays.wanted.merging(NamedWays.wanted) { one, _ in one }
        guard let map = try await VectorTile(tiles.content(.map, tile), wanted: wanted, edge: OpenMap.edge) else { throw AreaError.unreachable }
        var ways = AllWays(map, tile: tile), named = NamedWays(map, tile: tile)
        for trail in official { named.add(trail.name, ways.add(trail.line, tile: tile)) }
        return WayNet(ways, named, tile: tile)
    }

    /// Several at a time, and in the same order whichever comes first.
    private nonisolated func read(_ wanted: Set<Tile>) async -> [(Tile, Result<WayNet, any Error>)] {
        await withTaskGroup(of: (Tile, Result<WayNet, any Error>).self) { group in
            for tile in wanted {
                group.addTask { do { return try await (tile, .success(self.net(of: tile))) } catch { return (tile, .failure(error)) } }
            }
            var read: [(Tile, Result<WayNet, any Error>)] = []
            for await result in group { read.append(result) }
            return read.sorted { ($0.0.x, $0.0.y) < ($1.0.x, $1.0.y) }
        }
    }
}

extension Tile {
    /// The map ends where the date changes, and near the poles.
    var isOnMap: Bool { (0..<1 << z).contains(x) && (0..<1 << z).contains(y) }
}

/// Where somebody has walked already.
struct Walked: Sendable {
    /// Each metre again counts for so many more: out and back is what one does when any other way back is 2.5 times as long.
    static let dislike = 1.5
    /// Units: along the other side of a road is the same way.
    private let side: Double
    private var cells: Set<SIMD2<Int32>> = []

    init(_ lines: [[MapPlace]] = []) { self.init(lines.map { $0.map(\.point) }) }

    /// What is `side` units beside a line, up to twice as many, still counts.
    init(_ lines: [[Point]], side: Double = 6) {
        self.side = side
        for line in lines {
            each(line) { point, _ in
                let cell = cell(point)
                for x in -1...1 as ClosedRange<Int32> { for y in -1...1 as ClosedRange<Int32> { cells.insert(cell &+ SIMD2(x, y)) } }
            }
        }
    }

    var isEmpty: Bool { cells.isEmpty }

    /// The share of a line that goes there again.
    func share(of line: [Point]) -> Double {
        guard !cells.isEmpty else { return 0 }
        var all = 0.0, again = 0.0
        each(line) { point, length in
            all += length
            if cells.contains(cell(point)) { again += length }
        }
        return all > 0 ? again / all : 0
    }

    private func cell(_ point: Point) -> SIMD2<Int32> {
        let cell = (point / side).rounded(.down)
        return SIMD2(Int32(cell.x), Int32(cell.y))
    }

    /// The middle of every bit of a line, and its length.
    private func each(_ line: [Point], _ body: (Point, Double) -> Void) {
        for (from, to) in zip(line, line.dropFirst()) {
            let length = (to - from).length, bits = max(1, (length / side).rounded(.up))
            for bit in 0..<Int(bits) { body(from + (to - from) * ((Double(bit) + 0.5) / bits), length / bits) }
        }
    }
}

extension MapPlace {
    /// Units of the closest zoom level.
    var unitsPerMetre: Double {
        Double(1 << OpenMap.zoom) * OpenMap.edge / (40_075_016.7 * max(cos(latitude * .pi / 180), 0.01))
    }
}
