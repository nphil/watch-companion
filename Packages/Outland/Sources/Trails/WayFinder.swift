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
    /// The nets looked at last.
    private var known: [Tile: WayNet] = [:]
    private var order: [Tile] = []

    /// Metres between two places. Nobody touches the map farther from the last touch and means a certain way.
    private static let farthest = 25_000.0
    /// Tiles for one way.
    private static let mostTiles = 150

    init(_ tiles: TrailTiles) { self.tiles = tiles }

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

    func way(from start: MapPlace, to end: MapPlace, avoiding walked: Walked) async throws -> Leg {
        guard start != end else { return Leg(line: [start, end]) }
        guard [start, end].distances()[1] <= Self.farthest else { throw AreaError.tooLarge }
        let from = start.point, to = end.point, hops = max(1, Int((to - from).length / OpenMap.edge * 2))
        var search = WaySearch(from, to, walked)
        // Those in between are needed most likely, so they come all at once.
        let between = (0...hops).flatMap { Self.tiles(around: from + (to - from) * (Double($0) / Double(hops)), WaySearch.reach) }
        try await load(Set(between), into: &search)
        search.begin()
        while let tile = search.goOn() {
            guard search.count < Self.mostTiles else {
                search.add(tile, nil)
                continue
            }
            // Where one tile is missing, those around it will be, too.
            let around = [-1, 0, 1].flatMap { x in [-1, 0, 1].map { Tile(z: tile.z, x: tile.x + x, y: tile.y + $0) } }
            try await load(Set(around.filter { $0 == tile || search.isInReach($0) }), into: &search)
        }
        return try search.leg(start, end)
    }

    // MARK: Tiles

    static func tiles(around point: Point, _ room: Double) -> [Tile] {
        let low = ((point - room) / OpenMap.edge).rounded(.down), high = ((point + room) / OpenMap.edge).rounded(.down)
        return (Int(low.x)...Int(high.x)).flatMap { x in (Int(low.y)...Int(high.y)).map { Tile(z: OpenMap.zoom, x: x, y: $0) } }
    }

    func net(of tile: Tile) async throws -> WayNet {
        if let net = known[tile] { return net }
        let net = try await Self.read(tile, tiles)
        if known.updateValue(net, forKey: tile) == nil { order.append(tile) }
        if order.count > 100 { known[order.removeFirst()] = nil }
        return net
    }

    /// All of them but those that cannot be had. Fails when there is none.
    func nets(of tiles: [Tile]) async throws -> [WayNet] {
        let read = await read(Set(tiles))
        try Task.checkCancellation()
        let nets = read.compactMap { try? $0.1.get() }
        if nets.isEmpty, case .failure(let error)? = read.first?.1 { throw error }
        return nets
    }

    @concurrent private static func read(_ tile: Tile, _ tiles: TrailTiles) async throws -> WayNet {
        let bytes = try await tiles.content(.map, tile)
        guard let ways = AllWays(bytes, tile: tile), let named = NamedWays(bytes, tile: tile) else { throw AreaError.unreachable }
        return WayNet(ways, named, tile: tile)
    }

    private func load(_ wanted: Set<Tile>, into search: inout WaySearch) async throws {
        let read = await read(wanted.filter { !search.knows($0) })
        try Task.checkCancellation()
        for (tile, result) in read { search.add(tile, result) }
    }

    /// Several at a time, and in the same order whichever comes first.
    private func read(_ wanted: Set<Tile>) async -> [(Tile, Result<WayNet, any Error>)] {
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
