import AppSources
import Foundation
import Outland
import WatchLink

/// Finds hiking trails in the open map of the world: everything there that is a path, a dirt road or a signed hiking route
/// and has a name. The two map services learn which tiles somebody looks at, nothing else.
public final class TrailFinder: TrailSource {
    private let tiles: TrailTiles
    private let ground: Ground

    /// To be shown where trails are.
    public static let credits = OpenSources.credits

    /// So many tiles in one search, about 55 by 55 km in the middle of the United States: the map service asks for no
    /// more than somebody can look at.
    private static let mostTiles = 800
    /// So many more for trails that go on beyond the land searched, a few at a time.
    private static let mostBeyond = 240, mostSteps = 40

    /// `folder`: where the tiles stay, up to 150 MB; a place for caches will do.
    public init(keeping folder: URL, over web: (any Web)? = nil) {
        tiles = TrailTiles(keeping: folder, over: web ?? OpenSources.web)
        ground = Ground(tiles)
    }

    public func trails(in region: TrailRegion) -> AsyncThrowingStream<TrailSearch, any Error> {
        AsyncThrowingStream { listener in
            let task = Task {
                do {
                    try await search(region) { listener.yield($0) }
                    listener.finish()
                } catch {
                    listener.finish(throwing: error)
                }
            }
            listener.onTermination = { _ in task.cancel() }
        }
    }

    public func profile(of trail: Trail) async throws -> TrailProfile { try await ground.profile(of: trail) }

    public func route(of trail: Trail) async throws -> Route {
        // A point every 30 m at least, or the hills between two of them would be lost.
        let line = trail.way.spaced(30).places
        let heights = try await ground.heights(at: line)
        return Route(name: trail.name, sport: .hiking, points: zip(line, heights).map {
            Route.Point(latitude: $0.latitude, longitude: $0.longitude, height: $1)
        })
    }

    // MARK: Searching

    private func search(_ region: TrailRegion, _ heard: (TrailSearch) -> Void) async throws {
        let area = Rectangle(covering: region), middle = region.middle.point / OpenMap.edge - 0.5
        guard area.count <= Self.mostTiles else { throw AreaError.tooLarge }
        // What is nearest to the middle comes first.
        let order = (0..<area.count).map(area.tile).sorted {
            (Point(Double($0.x), Double($0.y)) - middle).length < (Point(Double($1.x), Double($1.y)) - middle).length
        }
        var found = Findings(), done = 0, last = ContinuousClock.now
        try await read(order) { tile, ways in
            found.add(ways, of: tile)
            done += 1
            if last.duration(to: .now) > .milliseconds(300) {
                heard(TrailSearch(share: 0.9 * Double(done) / Double(order.count), trails: found.trails(), isDone: false))
                last = .now
            }
        }
        var left = Self.mostBeyond
        for _ in 0..<Self.mostSteps {
            let beyond = found.beyond().prefix(left)
            guard !beyond.isEmpty else { break }
            left -= beyond.count
            try await read(Array(beyond)) { found.follow($1, to: $0) }
        }
        heard(TrailSearch(share: 1, trails: found.trails(), isDone: true))
    }

    /// Reads tiles, several at a time, and hands them over one by one.
    private func read(_ list: [Tile], _ take: (Tile, NamedWays) -> Void) async throws {
        let tiles = tiles
        try await withThrowingTaskGroup(of: (Tile, NamedWays).self) { group in
            var waiting = list.makeIterator()
            func start() {
                guard let tile = waiting.next() else { return }
                group.addTask {
                    guard let ways = try await NamedWays(tiles.content(.map, tile), tile: tile) else { throw AreaError.unreachable }
                    return (tile, ways)
                }
            }
            // Those that are kept already are read as fast as the phone can; the others wait for each other anyway.
            for _ in 0..<6 { start() }
            while let (tile, ways) = try await group.next() {
                try Task.checkCancellation()
                take(tile, ways)
                start()
            }
        }
    }
}

extension Rectangle {
    /// The tiles of the open map that show a region.
    init(covering region: TrailRegion) {
        let low = (MapPlace(latitude: region.north, longitude: region.west).point / OpenMap.edge).rounded(.down)
        let high = (MapPlace(latitude: region.south, longitude: region.east).point / OpenMap.edge).rounded(.down)
        let last = 1 << OpenMap.zoom - 1
        let (x, y) = (min(max(Int(low.x), 0), last), min(max(Int(low.y), 0), last))
        self.init(z: OpenMap.zoom, x: x, y: y, width: min(max(Int(high.x), x), last) - x + 1, height: min(max(Int(high.y), y), last) - y + 1)
    }
}

/// What a search has found so far.
private struct Findings {
    /// Everything that goes by one name.
    private struct Named {
        /// How often it is written which way.
        var spellings: [String: Int] = [:]
        var lengths: [Trail.Kind: Double] = [:]
        var lines: [[Point]] = []
        /// Tiles that were read for this name alone.
        var beyond: Set<Tile> = []
        var isNew = true
        var trails: [Trail] = []
        /// Tiles in which one of them goes on.
        var next: Set<Tile> = []
    }

    private var names: [String: Named] = [:]
    private var tiles: Set<Tile> = []

    /// Metres. What is shorter is the way to a bench.
    private static let shortest = 500.0
    /// Metres of a trail after which nobody asks where it ends: a day's walk and more.
    private static let longEnough = 60_000.0

    mutating func add(_ ways: NamedWays, of tile: Tile) {
        tiles.insert(tile)
        for way in ways.ways { add(way, to: Self.key(way.name)) }
    }

    /// Adds only what goes by the names that lead there.
    mutating func follow(_ ways: NamedWays, to tile: Tile) {
        for (key, named) in names where named.next.contains(tile) {
            names[key]!.next.remove(tile)
            names[key]!.beyond.insert(tile)
            names[key]!.isNew = true
        }
        for way in ways.ways {
            let key = Self.key(way.name)
            if names[key]?.beyond.contains(tile) == true { add(way, to: key) }
        }
    }

    private mutating func add(_ way: NamedWays.Way, to key: String) {
        guard !key.isEmpty else { return }
        names[key, default: Named()].spellings[way.name, default: 0] += 1
        names[key]!.lengths[way.kind, default: 0] += way.lines.reduce(0) { $0 + $1.length }
        names[key]!.lines += way.lines
        names[key]!.isNew = true
    }

    private static func key(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    mutating func trails() -> [Trail] {
        for (key, named) in names where named.isNew { names[key] = joined(named, key) }
        return names.values.flatMap(\.trails)
    }

    /// The tiles in which trails go on that have not been read, those of the shortest trails first.
    mutating func beyond() -> [Tile] {
        _ = trails()
        let open = names.values.filter { !$0.next.isEmpty }.sorted { ($0.trails.first?.metres ?? 0) < ($1.trails.first?.metres ?? 0) }
        var seen: Set<Tile> = []
        return open.flatMap { $0.next.sorted { ($0.y, $0.x) < ($1.y, $1.x) } }.filter { seen.insert($0).inserted }
    }

    private func joined(_ named: Named, _ key: String) -> Named {
        var named = named
        named.isNew = false
        named.next = []
        let kind = named.lengths.max { ($0.value, $0.key.rawValue) < ($1.value, $1.key.rawValue) }?.key ?? .path
        let name = named.spellings.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? key
        let net = TrailNet(named.lines), all = tiles.union(named.beyond)
        var trails: [Trail] = [], taken: Set<String> = []
        for walk in net.walks(likesLoops: Self.goesAround(key)) {
            let next = Set(walk.ends.flatMap { Self.around($0) }).subtracting(all)
            let way = walk.line.map { MapPlace($0) }
            guard way.count > 1 else { continue }
            let trail = Trail(id: "", name: name, kind: kind, way: way, isLoop: walk.isLoop, isOpenEnded: !next.isEmpty)
            if trail.metres < Self.longEnough { named.next.formUnion(next) }
            if trail.metres >= Self.shortest || trail.isOpenEnded { trails.append(trail) }
        }
        // The longest one has the plain id when two of one name lie side by side.
        named.trails = trails.sorted { $0.metres > $1.metres }.map { trail in
            let middle = trail.box.middle, place = "\(Int((middle.latitude * 50).rounded(.down))),\(Int((middle.longitude * 50).rounded(.down)))"
            let plain = "\(key)@\(place)", id = (1...).lazy.map { $0 == 1 ? plain : "\(plain)#\($0)" }.first { taken.insert($0).inserted }!
            return Trail(id: id, name: name, kind: kind, way: trail.way, isLoop: trail.isLoop, isOpenEnded: trail.isOpenEnded)
        }
        return named
    }

    /// Words for a way that comes back to where it began.
    private static func goesAround(_ key: String) -> Bool {
        ["loop", "circuit", "circular", "ring", "rundweg", "runde", "boucle", "anello", "circular"].contains { word in
            key.split { !$0.isLetter }.contains { $0 == word || word.count > 5 && $0.hasSuffix(word) }
        }
    }

    /// The tiles a point belongs to: two or more when it lies on an edge.
    private static func around(_ point: Point) -> Set<Tile> {
        let low = ((point - 0.5) / OpenMap.edge).rounded(.down), high = ((point + 0.5) / OpenMap.edge).rounded(.down)
        return Set([low.x, high.x].flatMap { x in [low.y, high.y].map { Tile(z: OpenMap.zoom, x: Int(x), y: Int($0)) } })
    }
}
