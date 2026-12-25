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
    /// Gaps looked into.
    private static let mostGaps = 200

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
        heard(TrailSearch(share: 0.93, trails: found.trails(), isDone: false))
        try await each(Array(found.gaps().prefix(Self.mostGaps))) { gap in
            (gap.name, try await self.bridge(gap.from, gap.to))
        } take: { name, line in
            if let line { found.close(line, in: name) }
        }
        heard(TrailSearch(share: 0.97, trails: found.trails(), isDone: false))
        let ends = Dictionary(grouping: found.arrivals()) { Tile(z: OpenMap.zoom, x: Int($0.x / OpenMap.edge), y: Int($0.y / OpenMap.edge)) }
        var near: [Point: Double] = [:]
        try await each(Array(ends)) { tile, points -> [(Point, Double)] in
            guard let ways = try await self.ways(on: tile) else { return [] }
            return points.map { ($0, ways.arrival(at: $0)) }
        } take: { for (point, far) in $0 { near[point] = far } }
        found.arrive(near)
        heard(TrailSearch(share: 1, trails: found.trails(), isDone: true))
    }

    /// The way between two ends of a trail over what does not carry its name. Nil when there is none, or only a long detour.
    private func bridge(_ from: Point, _ to: Point) async throws -> [Point]? {
        let far = (to - from).length, room = far * 0.35 + 100
        let low = pointwiseMin(from, to) - room, high = pointwiseMax(from, to) + room
        let first = (low / OpenMap.edge).rounded(.down), last = (high / OpenMap.edge).rounded(.down)
        var pieces: [(line: [Point], dislike: Double)] = []
        for x in Int(first.x)...Int(last.x) {
            for y in Int(first.y)...Int(last.y) {
                for way in try await ways(on: Tile(z: OpenMap.zoom, x: x, y: y))?.ways ?? [] {
                    let box = way.line.reduce((way.line[0], way.line[0])) { (pointwiseMin($0.0, $1), pointwiseMax($0.1, $1)) }
                    if all(box.1 .>= low) && all(box.0 .<= high) { pieces.append((way.line, way.dislike)) }
                }
            }
        }
        guard let line = TrailNet(pieces: pieces, marks: [from, to]).way(from, to), line.length < far * 1.7 + 60 else { return nil }
        return line
    }

    /// Nil when it cannot be had: the trails are found without it.
    private func ways(on tile: Tile) async throws -> AllWays? {
        try Task.checkCancellation()
        guard let bytes = try? await tiles.content(.map, tile) else { return nil }
        return AllWays(bytes, tile: tile)
    }

    /// Reads tiles, several at a time, and hands them over one by one.
    private func read(_ list: [Tile], _ take: (Tile, NamedWays) -> Void) async throws {
        try await each(list) { [tiles] tile in
            guard let ways = try await NamedWays(tiles.content(.map, tile), tile: tile) else { throw AreaError.unreachable }
            return (tile, ways)
        } take: { take($0.0, $0.1) }
    }

    /// Does the work for each of them, a few at a time, and hands over what comes of it one by one.
    private func each<Item: Sendable, Result: Sendable>(_ list: [Item], _ work: @escaping @Sendable (Item) async throws -> Result,
                                                        take: (Result) -> Void) async throws {
        try await withThrowingTaskGroup(of: Result.self) { group in
            var waiting = list.makeIterator()
            // Tiles that are kept already are read as fast as the phone can; the others wait for each other anyway.
            for _ in 0..<6 { if let item = waiting.next() { group.addTask { try await work(item) } } }
            while let result = try await group.next() {
                try Task.checkCancellation()
                take(result)
                if let item = waiting.next() { group.addTask { try await work(item) } }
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
        var gaps: [(from: Point, to: Point)] = []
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

    /// What is missing between the parts of a trail, for the longest trails first. Forest roads are what they are.
    func gaps() -> [(name: String, from: Point, to: Point)] {
        names.filter { !$0.value.gaps.isEmpty && $0.value.trails.first?.kind != .track }
            .sorted { ($0.value.trails.first?.metres ?? 0, $1.key) > ($1.value.trails.first?.metres ?? 0, $0.key) }
            .flatMap { name, named in named.gaps.map { (name, $0.from, $0.to) } }
    }

    mutating func close(_ line: [Point], in name: String) {
        // One that runs along the trail itself leads nowhere new.
        let steps = stride(from: 0, to: line.count, by: Swift.max(1, line.count / 12)).map { line[$0] }
        let along = steps.count { step in names[name]!.lines.contains { $0.distance(to: step) < 3 } }
        guard along * 3 <= steps.count + 3 else { return }
        names[name]!.lines.append(line)
        names[name]!.isNew = true
    }

    /// The places where one may arrive to walk one of the trails.
    func arrivals() -> [Point] { names.values.flatMap(\.trails).filter { $0.kind != .track }.flatMap(Self.beginnings) }

    /// Turns the trails so that they begin where a car park or a road is nearest.
    mutating func arrive(_ near: [Point: Double]) {
        for (name, named) in names {
            names[name]!.trails = named.trails.map { trail in
                guard trail.kind != .track else { return trail }
                let places = Self.beginnings(trail), far = places.map { near[$0] ?? .infinity }
                guard let best = far.min(), best.isFinite, let at = far.firstIndex(of: best), far[0] > best + 15 else { return trail }
                guard trail.isRing else { return trail.with(way: trail.way.reversed()) }
                let start = trail.way.firstIndex { $0.point == places[at] } ?? 0
                return trail.with(way: Array(trail.way[start...] + trail.way[1...start]))
            }
        }
    }

    /// Its two ends; of a ring some places all around, and of one with a way to it the end of that.
    private static func beginnings(_ trail: Trail) -> [Point] {
        if trail.isRing { return stride(from: 0, to: trail.way.count - 1, by: Swift.max(1, trail.way.count / 24)).map { trail.way[$0].point } }
        return trail.isLoop ? [] : [trail.way[0].point, trail.way[trail.way.count - 1].point]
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
        named.gaps = net.gaps()
        var trails: [Trail] = [], taken: Set<String> = []
        for walk in net.walks(likesLoops: Self.goesAround(key)) {
            let next = Set(walk.ends.flatMap { Self.around($0) }).subtracting(all)
            let way = walk.line.map { MapPlace($0) }
            guard way.count > 1 else { continue }
            let trail = Trail(id: "", name: name, kind: kind, way: way, isLoop: walk.isLoop, isOpenEnded: !next.isEmpty, isRing: walk.isRing)
            if trail.metres < Self.longEnough { named.next.formUnion(next) }
            if trail.metres >= Self.shortest || trail.isOpenEnded { trails.append(trail) }
        }
        // The longest one has the plain id when two of one name lie side by side.
        named.trails = trails.sorted { $0.metres > $1.metres }.map { trail in
            let middle = trail.box.middle, place = "\(Int((middle.latitude * 50).rounded(.down))),\(Int((middle.longitude * 50).rounded(.down)))"
            let plain = "\(key)@\(place)", id = (1...).lazy.map { $0 == 1 ? plain : "\(plain)#\($0)" }.first { taken.insert($0).inserted }!
            return trail.with(id: id)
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
