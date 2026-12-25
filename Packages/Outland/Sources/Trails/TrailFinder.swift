import AppSources
import Foundation
import Outland
import WatchLink

/// Finds hiking trails in the open map of the world: everything there that is a path, a dirt road or a signed hiking route
/// and has a name. In the United States it adds the official trails that the open map lacks (`OfficialTrails`). The two map
/// services learn which tiles somebody looks at and the U.S. Geological Survey which squares, nothing else.
public final class TrailFinder: TrailSource {
    private let tiles: TrailTiles
    private let ground: Ground
    let wayFinder: WayFinder
    /// How long the official trails may take, from the start of a search.
    private let patience: Duration

    /// To be shown where trails are.
    public static let credits = OpenSources.credits + [OfficialTrails.credit]

    /// So many tiles in one search, about 55 by 55 km in the middle of the United States: the map service asks for no
    /// more than somebody can look at.
    private static let mostTiles = 800
    /// So many more for trails that go on beyond the land searched, a few at a time.
    private static let mostBeyond = 240, mostSteps = 40
    /// Gaps looked into.
    private static let mostGaps = 200
    /// Squares of official trails for those that go on beyond the ones asked for first.
    private static let mostSquaresBeyond = 16

    /// `folder`: where the tiles stay, up to 150 MB; a place for caches will do.
    public convenience init(keeping folder: URL, over web: (any Web)? = nil) {
        self.init(keeping: folder, over: web ?? OpenSources.web, patience: .seconds(8))
    }

    init(keeping folder: URL, over web: any Web, patience: Duration) {
        tiles = TrailTiles(keeping: folder, over: web)
        ground = Ground(tiles)
        wayFinder = WayFinder(tiles)
        self.patience = patience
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

    public func route(of trail: Trail) async throws -> Route { try await route(along: trail.way, name: trail.name) }

    public func route(along line: [MapPlace], name: String) async throws -> Route {
        let line = line.spaced(Ground.pace).places
        let heights = try await ground.heights(at: line)
        return Route(name: name, sport: .hiking, points: zip(line, heights).map {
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
        // Asked for on the side, so that nothing of the open map waits for it.
        async let asked = official(area)
        var found = Findings(), done = 0, last = ContinuousClock.now
        try await read(order) { tile, ways in
            found.add(ways.ways, of: tile)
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
        var official = await asked ?? Findings()
        try Task.checkCancellation()
        official.drop(knownTo: &found, read: area)
        let arrivals = found.arrivals() + official.arrivals()
        let ends = Dictionary(grouping: arrivals) { Tile(z: OpenMap.zoom, x: Int($0.x / OpenMap.edge), y: Int($0.y / OpenMap.edge)) }
        var near: [Point: Double] = [:]
        try await each(Array(ends)) { tile, points -> [(Point, Double)] in
            guard let ways = try await self.ways(on: tile) else { return [] }
            return points.map { ($0, ways.arrival(at: $0)) }
        } take: { for (point, far) in $0 { near[point] = far } }
        found.arrive(near)
        official.arrive(near)
        let added = official.trails()
        await wayFinder.learn(added)
        heard(TrailSearch(share: 1, trails: found.trails() + added, isDone: true))
    }

    /// The official trails of the squares that hold the area, those that touch it followed to their ends. Nil outside the
    /// United States, and when the server fails or takes too long: the search ends without them.
    private func official(_ area: Rectangle) async -> Findings? {
        let squares = OfficialTrails.squares(covering: area)
        guard !squares.isEmpty else { return nil }
        let end = ContinuousClock.now + patience
        var found = Findings(zoom: OfficialTrails.zoom, room: TrailNet.across), seen: Set<Int> = []
        // Two at a time: the map has the other two while the server thinks.
        func read(_ list: [Tile]) async throws {
            try await each(list, atOnce: 2) { [tiles] square in
                try await (square, OfficialTrails.pieces(tiles.official(square, until: end)))
            } take: { square, pieces in
                found.add(pieces.filter { seen.insert($0.id).inserted }.map(\.way), of: square)
            }
        }
        do { try await read(squares) } catch { return nil }
        let near = found.keys(touching: area)
        var left = Self.mostSquaresBeyond
        for _ in 0..<Self.mostSteps {
            let beyond = found.beyond(of: near).prefix(left)
            guard !beyond.isEmpty else { break }
            left -= beyond.count
            // What cannot be had leaves a trail open at that end.
            do { try await read(Array(beyond)) } catch { break }
            found.renew()
        }
        return found
    }

    /// The way between two ends of a trail over what does not carry its name. Nil when there is none, or only a long detour.
    private func bridge(_ from: Point, _ to: Point) async throws -> [Point]? {
        // Twice as far at most, even along a large road: no need to look any farther.
        let most = 2 * (to - from).length + 60, leg = try? await wayFinder.way(from: MapPlace(from), to: MapPlace(to), for: most * 3.6 + 300)
        try Task.checkCancellation()
        // A few steps over the land are the verge of a road.
        guard let leg, leg.straight.reduce(0, { $0 + ($1.distances().last ?? 0) }) < 60 else { return nil }
        let line = leg.line.map(\.point)
        return line.length < most ? line : nil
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
    private func each<Item: Sendable, Result: Sendable>(_ list: [Item], atOnce: Int = 6,
                                                        _ work: @escaping @Sendable (Item) async throws -> Result,
                                                        take: (Result) -> Void) async throws {
        try await withThrowingTaskGroup(of: Result.self) { group in
            var waiting = list.makeIterator()
            // Tiles that are kept already are read as fast as the phone can; the others wait for each other anyway.
            for _ in 0..<atOnce { if let item = waiting.next() { group.addTask { try await work(item) } } }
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

    /// Whether a point is on one of these tiles of the open map.
    func holds(_ point: Point) -> Bool {
        let tile = (point / OpenMap.edge).rounded(.down)
        return tile.x >= Double(x) && tile.x < Double(x + width) && tile.y >= Double(y) && tile.y < Double(y + height)
    }
}

/// What a search has found so far, in the open map or in the official data.
private struct Findings {
    /// Everything that goes by one name.
    private struct Named {
        /// How often it is written which way.
        var spellings: [String: Int] = [:]
        var lengths: [Trail.Kind: Double] = [:]
        var publishers: [String: Double] = [:]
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
    /// The zoom level of what it is read by, and how near to the edge of one an end has to be to go on in the next.
    private let zoom: Int, room: Double

    init(zoom: Int = OpenMap.zoom, room: Double = 0.5) { (self.zoom, self.room) = (zoom, room) }

    /// Metres. What is shorter is the way to a bench.
    private static let shortest = 500.0
    /// Metres of a trail after which nobody asks where it ends: a day's walk and more.
    private static let longEnough = 60_000.0
    /// An official trail of which most runs within 30 m of what the open map has by name is on the open map. In four
    /// pieces of land nearly all had less than 20 % or more than 80 % of that.
    private static let known = 0.5
    private static let beside = 30.0
    /// Metres: the same name so near is the same trail, drawn differently.
    private static let sameName = 150.0
    /// Metres of a long trail that have to show where the open map was read, to tell whether it has it.
    private static let enoughToTell = 2000.0

    mutating func add(_ ways: [NamedWays.Way], of tile: Tile) {
        tiles.insert(tile)
        for way in ways { add(way, to: way.name.letters) }
    }

    /// Adds only what goes by the names that lead there.
    mutating func follow(_ ways: NamedWays, to tile: Tile) {
        for (key, named) in names where named.next.contains(tile) {
            names[key]!.next.remove(tile)
            names[key]!.beyond.insert(tile)
            names[key]!.isNew = true
        }
        for way in ways.ways {
            let key = way.name.letters
            if names[key]?.beyond.contains(tile) == true { add(way, to: key) }
        }
    }

    private mutating func add(_ way: NamedWays.Way, to key: String) {
        guard !key.isEmpty else { return }
        let length = way.lines.reduce(0) { $0 + $1.length }
        names[key, default: Named()].spellings[way.name, default: 0] += 1
        names[key]!.lengths[way.kind, default: 0] += length
        if let publisher = way.publisher { names[key]!.publishers[publisher, default: 0] += length }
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
        let bit = line.length / 12, lines = names[name]!.lines
        let along = (0..<12).count { step in
            let point = line.point(at: bit * (Double(step) + 0.5))
            return lines.contains { $0.distance(to: point) < 3 }
        }
        guard along < 8 else { return }
        names[name]!.lines.append(line)
        names[name]!.isNew = true
    }

    /// The names with a part in the area, which is a rectangle of the open map.
    func keys(touching area: Rectangle) -> Set<String> {
        Set(names.filter { $0.value.lines.contains { $0.contains(where: area.holds) } }.keys)
    }

    /// Joins everything anew: what goes on where may have changed with what has been read.
    mutating func renew() {
        for key in names.keys { names[key]!.isNew = true }
    }

    /// Leaves the trails that the open map does not have. `open` is what it has, `area` the part of it that was read: a
    /// trail of which little shows there cannot be told, and is left to a search where it is.
    mutating func drop(knownTo open: inout Findings, read area: Rectangle) {
        let ids = Set(open.trails().map(\.id)), theirs = open.names.values.flatMap(\.lines)
        let candidates = trails().filter { $0.metres >= Self.shortest }.sorted { ($0.metres, $1.id) > ($1.metres, $0.id) }
        guard !candidates.isEmpty else { return names = [:] }
        var namesakes: [String: [[Point]]] = [:]
        for named in open.names.values {
            for name in Set(named.spellings.keys.flatMap(Self.signs)) { namesakes[name, default: []] += named.lines }
        }
        // The open map's lines first, then the official ones, which count once they are taken.
        let weave = Weave(theirs + candidates.map { $0.way.map(\.point) })
        var taken: Set<Int> = []
        for (index, trail) in candidates.enumerated() {
            // Units of the closest zoom level to a metre.
            let metre = OpenMap.edge * Double(1 << OpenMap.zoom) / (40_075_017 * cos(trail.start.latitude * .pi / 180))
            let samples = trail.way.spaced(Ground.pace).places.map(\.point)
            var had = 0, new = 0
            for point in samples {
                if !weave.near(point, within: Self.beside * metre, where: { line, _ in line < theirs.count || taken.contains(line) }).isEmpty {
                    had += 1
                } else if area.holds(point) {
                    new += 1
                }
            }
            // Half of it, or enough of a long one.
            let told = 2 * (had + new) >= samples.count || Double(had + new) * Ground.pace >= Self.enoughToTell
            guard told, Double(had) < Self.known * Double(had + new) else { continue }
            let near = Self.sameName * metre, beside = Self.signs(trail.name).flatMap { namesakes[$0] ?? [] }
            if samples.enumerated().contains(where: { at, point in at % 4 == 0 && beside.contains { $0.distance(to: point) < near } }) {
                continue
            }
            taken.insert(theirs.count + index)
        }
        let kept = Set(taken.map { candidates[$0 - theirs.count].id })
        for (key, named) in names {
            names[key]!.trails = named.trails.filter { kept.contains($0.id) }.map { trail in
                // Two places may give the same number to two of one name.
                ids.contains(trail.id) ? trail.with(id: trail.id + "#official") : trail
            }
        }
    }

    /// The places where one may arrive to walk one of the trails.
    func arrivals() -> [Point] { names.values.flatMap(\.trails).flatMap(Self.beginnings) }

    /// Turns the trails so that they begin where a car park or a road is nearest, and notes which could begin at their end.
    mutating func arrive(_ near: [Point: Double]) {
        for (name, named) in names {
            names[name]!.trails = named.trails.map { trail in
                let places = Self.beginnings(trail), far = places.map { near[$0] ?? .infinity }
                guard let best = far.min(), let worst = far.max(), let at = far.firstIndex(of: best) else { return trail }
                let isBetter = far[0] > best + 15
                if trail.isRing {
                    guard isBetter, let start = trail.way.firstIndex(where: { $0.point == places[at] }) else { return trail }
                    return trail.with(way: Array(trail.way[start...] + trail.way[1...start]))
                }
                // A walk of 200 m, or hardly more than at the start: so is it, too, where no road is near to either.
                return trail.with(way: isBetter ? trail.way.reversed() : nil, canStartAtEnd: !trail.isOpenEnded && worst <= max(100, best + 50))
            }
        }
    }

    /// Its two ends; of a ring some places all around, and of one with a way to it the end of that.
    private static func beginnings(_ trail: Trail) -> [Point] {
        if trail.isRing { return stride(from: 0, to: trail.way.count - 1, by: Swift.max(1, trail.way.count / 24)).map { trail.way[$0].point } }
        return trail.isLoop ? [] : [trail.way[0].point, trail.way[trail.way.count - 1].point]
    }

    /// What is left of a name without the words for what it is.
    private static func core(_ name: String) -> String {
        name.words.filter { !["the", "trail", "path", "road", "fire", "forest", "service", "greenway"].contains($0) }.joined()
    }

    /// What a name may be known by beside another one: of each of its parts what is left without numbers. So "Elk Trail #25"
    /// and "GW - 025 - Elk Trail" are "ELK".
    private static func signs(_ name: String) -> [String] {
        name.components(separatedBy: " - ").map { core($0.words.filter { !$0.allSatisfy(\.isNumber) }.joined(separator: " ")) }
            .filter { !$0.isEmpty }
    }

    /// Leaves one of two trails with nearly the same name on the same line: "Mill Fire Road", and "Mill Road" for the route
    /// that runs on it.
    private static func single(_ trails: [Trail]) -> [Trail] {
        let ranks: [Trail.Kind] = [.signed, .path, .track]
        return Dictionary(grouping: trails) { core($0.name) }.values.flatMap { same in
            same.sorted { (ranks.firstIndex(of: $0.kind)!, $0.id) < (ranks.firstIndex(of: $1.kind)!, $1.id) }.reduce(into: [Trail]()) { kept, trail in
                let line = trail.line.map(\.point)
                let isKnown = kept.contains { other in
                    guard abs(other.metres - trail.metres) < 0.05 * trail.metres + 50 else { return false }
                    let along = other.line.map(\.point)
                    return line.allSatisfy { along.distance(to: $0) < 25 }
                }
                if !isKnown { kept.append(trail) }
            }
        }
    }

    mutating func trails() -> [Trail] {
        for (key, named) in names where named.isNew { names[key] = joined(named, key) }
        return Self.single(names.values.flatMap(\.trails))
    }

    /// The tiles in which trails go on that have not been read, those of the shortest trails first. `keys`: of these names
    /// only.
    mutating func beyond(of keys: Set<String>? = nil) -> [Tile] {
        _ = trails()
        let open = names.filter { !$0.value.next.isEmpty && keys?.contains($0.key) != false }.values
            .sorted { ($0.trails.first?.metres ?? 0) < ($1.trails.first?.metres ?? 0) }
        var seen: Set<Tile> = []
        return open.flatMap { $0.next.sorted { ($0.y, $0.x) < ($1.y, $1.x) } }.filter { seen.insert($0).inserted }
    }

    private func joined(_ named: Named, _ key: String) -> Named {
        var named = named
        named.isNew = false
        named.next = []
        // A dirt road that is signed for hikers all the way is a hiking route.
        let most = named.lengths.max { ($0.value, $0.key.rawValue) < ($1.value, $1.key.rawValue) }
        let kind = named.lengths[.signed] ?? 0 > 0.8 * (most?.value ?? 0) ? .signed : most?.key ?? .path
        let name = named.spellings.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? key
        let net = TrailNet(named.lines), all = tiles.union(named.beyond)
        named.gaps = net.gaps()
        var trails: [Trail] = [], taken: Set<String> = []
        for walk in net.walks(likesLoops: Self.goesAround(name)) {
            let next = Set(walk.ends.flatMap { around($0) }).subtracting(all)
            let way = walk.line.map { MapPlace($0) }
            guard way.count > 1 else { continue }
            let trail = Trail(id: "", name: name, kind: kind, way: way, isLoop: walk.isLoop, isOpenEnded: !next.isEmpty, isRing: walk.isRing,
                              publisher: named.publishers.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key)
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
    private static func goesAround(_ name: String) -> Bool {
        let words = name.words
        return ["loop", "circuit", "circular", "ring", "runde", "rundweg", "boucle", "anello"].contains { sign in
            words.contains { $0 == sign || sign.count > 5 && $0.hasSuffix(sign) }
        }
    }

    /// The tiles a point belongs to: two or more when it lies on an edge.
    private func around(_ point: Point) -> Set<Tile> {
        let edge = OpenMap.edge * Double(1 << (OpenMap.zoom - zoom))
        let low = ((point - room) / edge).rounded(.down), high = ((point + room) / edge).rounded(.down)
        return Set([low.x, high.x].flatMap { x in [low.y, high.y].map { Tile(z: zoom, x: Int(x), y: Int($0)) } })
    }
}

extension String {
    /// Its letters and digits alone: signs, maps and routes write "Sam's Ridge" and "Sams Ridge", "White Oak" and "Whiteoak".
    var letters: String { words.joined() }

    fileprivate var words: [Substring] {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }
    }
}
