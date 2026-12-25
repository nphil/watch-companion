import AppSources
import Foundation
import Outland

/// The tiles in which trails are found, those with the heights and the squares of official trails. They come from the two
/// map services and the U.S. Geological Survey, four at a time, and stay in a folder: looking at the same land again costs
/// nothing, and works without a network.
actor TrailTiles {
    enum Kind: String { case map, heights }

    private let folder: URL
    private let download: Download
    private var address: (text: String, at: Date)?
    /// Whoever asks for a tile that somebody waits for already waits with them.
    private var loading: [String: Task<[UInt8], any Error>] = [:]
    private var free = OpenSources.atOnce
    private var queue: [CheckedContinuation<Void, Never>] = []

    /// The open map is made anew every week, but trails hardly change.
    private static let freshFor = 30 * 86_400.0
    private static let officialFreshFor = 90 * 86_400.0
    private static let mostKept = 150_000_000

    init(keeping folder: URL, over web: any Web) {
        (self.folder, download) = (folder, Download(web: web))
        Task(priority: .utility) { Self.tidy(folder) }
    }

    func content(_ kind: Kind, _ tile: Tile) async throws -> [UInt8] {
        let name = "\(kind.rawValue)-\(tile.z)-\(tile.x)-\(tile.y)"
        if let under = loading[name] { return try await under.value }
        let task = Task {
            try await kept(name, for: Self.freshFor) { try await download.get(kind == .map ? mapAddress() : OpenSources.heights, tile) }
        }
        loading[name] = task
        defer { loading[name] = nil }
        return try await task.value
    }

    /// The official trails of one square, or a failure at `end` at the latest. Unlike a tile it is not shared with whoever
    /// else asks, so that it stops with the one who does.
    func official(_ square: Tile, until end: ContinuousClock.Instant) async throws -> [UInt8] {
        try await kept("trails-\(square.z)-\(square.x)-\(square.y)", for: Self.officialFreshFor) { [download] in
            guard ContinuousClock.now < end else { throw AreaError.unreachable }
            return try await withThrowingTaskGroup(of: [UInt8].self) { group in
                group.addTask { try await OfficialTrails.answer(of: square, over: download) }
                group.addTask {
                    try await Task.sleep(until: end, clock: .continuous)
                    throw AreaError.unreachable
                }
                defer { group.cancelAll() }
                return try await group.next()!
            }
        }
    }

    /// What the folder has of this name, unless it is older than that and there is a newer one to be had.
    private func kept(_ name: String, for freshFor: Double, or get: () async throws -> [UInt8]) async throws -> [UInt8] {
        let file = folder.appending(path: name)
        let kept = try? Data(contentsOf: file)
        let made = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let kept, let made, Date.now.timeIntervalSince(made) < freshFor { return [UInt8](kept) }
        await enter()
        defer { leave() }
        do {
            try Task.checkCancellation()
            let bytes = try await get()
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? Data(bytes).write(to: file, options: .atomic)
            return bytes
        } catch {
            // An old one is better than none.
            if let kept { return [UInt8](kept) }
            throw error
        }
    }

    private func mapAddress() async throws -> String {
        if let address, Date.now.timeIntervalSince(address.at) < 86_400 { return address.text }
        let text = try await download.address(for: 1)
        address = (text, .now)
        return text
    }

    // MARK: Four at a time

    private func enter() async {
        if free > 0 { free -= 1 } else { await withCheckedContinuation { queue.append($0) } }
    }

    private func leave() {
        if queue.isEmpty { free += 1 } else { queue.removeFirst().resume() }
    }

    /// Lets go of what nobody has looked at for longest.
    private static func tidy(_ folder: URL) {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []
        let known = files.compactMap { file -> (file: URL, bytes: Int, made: Date)? in
            guard let values = try? file.resourceValues(forKeys: keys), let made = values.contentModificationDate else { return nil }
            return (file, values.fileSize ?? 0, made)
        }
        var bytes = 0
        for (file, size, _) in known.sorted(by: { $0.made > $1.made }) {
            bytes += size
            if bytes > mostKept { try? FileManager.default.removeItem(at: file) }
        }
    }
}

/// The ways with a name on one tile of the open map, in units of the closest zoom level, cut off at its edges.
struct NamedWays: Sendable {
    struct Way: Sendable {
        var name: String
        var kind: Trail.Kind
        var lines: [[Point]]
        /// Nil for the open map.
        var publisher: String?
    }

    private(set) var ways: [Way] = []

    /// Hiking routes: international, national, regional, local.
    private static let networks: Set = ["iwn", "nwn", "rwn", "lwn"]
    /// Paths that nobody goes to for a walk.
    private static let indoors: Set = ["corridor", "platform", "steps", "pedestrian"]
    static let wanted: [String: Set<String>] = [
        "transportation_name": Set(["class", "subclass", "name", "name:latin", "name_int"]
            + (1...6).flatMap { ["route_\($0)_network", "route_\($0)_name"] }),
    ]

    /// Nil when the bytes are damaged.
    init?(_ bytes: [UInt8], tile: Tile) {
        guard let map = VectorTile(bytes, wanted: Self.wanted, edge: OpenMap.edge) else { return nil }
        self.init(map, tile: tile)
    }

    init(_ map: VectorTile, tile: Tile) {
        let corner = Point(Double(tile.x), Double(tile.y)) * OpenMap.edge, whole = Rectangle(z: tile.z, x: 0, y: 0, width: 1, height: 1)
        for way in map["transportation_name"] {
            guard case .lines(let lines) = way.shape else { continue }
            var names: [(String, Trail.Kind)] = []
            if let name = Self.name(way), !Self.isForCarts(name) {
                switch way["class"] {
                case "path" where !Self.indoors.contains(way["subclass"] ?? ""): names.append((name, .path))
                case "track": names.append((name, .track))
                default: break
                }
            }
            for number in 1...6 where Self.networks.contains(way["route_\(number)_network"] ?? "") {
                guard let name = way["route_\(number)_name"].map(Self.clean), !name.isEmpty else { continue }
                // It often has the name of its ways.
                names.removeAll { $0.0 == name }
                names.append((name, .signed))
            }
            guard !names.isEmpty else { continue }
            let parts = lines.flatMap { cut($0, into: whole, edge: OpenMap.edge).flatMap(\.pieces) }.map { $0.map { corner + $0 } }
            ways += names.map { Way(name: $0.0, kind: $0.1, lines: parts) }
        }
    }

    mutating func add(_ name: String, _ lines: [[Point]]) { ways.append(Way(name: name, kind: .path, lines: lines)) }

    /// In letters that everybody here can read, where the map has them.
    private static func name(_ way: VectorTile.Feature) -> String? {
        let names = [way["name"], way["name:latin"], way["name_int"]].compactMap { $0.map(clean) }.filter { !$0.isEmpty }
        return names.first { $0.unicodeScalars.allSatisfy { $0.value < 0x250 || (0x2010...0x2026).contains($0.value) } } ?? names.first
    }

    /// Without the marks for the direction of writing and the like, which nobody sees. "Ridge trail" is "Ridge Trail", as
    /// the other pieces of the same trail are written.
    private static func clean(_ name: String) -> String {
        let name = String(String.UnicodeScalarView(name.unicodeScalars.filter { ![.format, .control].contains($0.properties.generalCategory) }))
            .trimmingCharacters(in: .whitespaces)
        for ending in [" trail", " path"] where name.hasSuffix(ending) && name.first?.isUppercase == true {
            return String(name.dropLast(ending.count)) + ending.capitalized
        }
        return name
    }

    /// The lanes of a golf course are paths on the map, too.
    private static func isForCarts(_ name: String) -> Bool {
        let name = name.lowercased()
        return name.contains("golf") || name.contains("cart path")
    }
}

/// All ways on one tile that somebody on foot may take, and the car parks: for what the names leave out.
struct AllWays: Sendable {
    struct Way: Sendable {
        /// How little a hiker likes to walk there: 1 on a trail, which this layer of a tile cannot tell from any other path.
        /// Never on a highway, but one may arrive on it.
        var dislike: Double
        var isRoad: Bool
        /// Private or closed, says the map: most of the forest roads behind a gate, and many a private one.
        var isClosed = false
        /// A bridge or a tunnel: what it crosses is below or above it.
        var isOffGround = false
        var line: [Point]
    }

    private(set) var ways: [Way] = []
    /// What the tile shows of them beyond its edges, 30 m.
    private(set) var outside: [Way] = []
    private(set) var parking: [Point] = []

    static let wanted: [String: Set<String>] = ["transportation": ["class", "subclass", "access", "foot", "brunnel"], "poi": ["class"]]

    /// Nil when the bytes are damaged.
    init?(_ bytes: [UInt8], tile: Tile) {
        guard let map = VectorTile(bytes, wanted: Self.wanted, edge: OpenMap.edge) else { return nil }
        self.init(map, tile: tile)
    }

    init(_ map: VectorTile, tile: Tile) {
        let corner = Point(Double(tile.x), Double(tile.y)) * OpenMap.edge
        for way in map["transportation"] {
            guard case .lines(let lines) = way.shape else { continue }
            var (dislike, isRoad): (Double, Bool)
            switch way["class"] {
            case "path" where way["subclass"] != "corridor" && way["subclass"] != "platform": (dislike, isRoad) = (1.2, false)
            case "track": (dislike, isRoad) = (1.25, false)
            case "service", "minor": (dislike, isRoad) = (1.8, true)
            case "tertiary": (dislike, isRoad) = (2.4, true)
            case "secondary", "primary": (dislike, isRoad) = (3.6, true)
            case "trunk": (dislike, isRoad) = (.infinity, true)
            default: continue
            }
            var isClosed = false
            switch way["foot"] {
            case "no", "private":
                guard isRoad else { continue }
                dislike = .infinity
            case nil: isClosed = way["access"] == "no"
            default: break
            }
            // Nobody has to go up a private drive.
            if isClosed && isRoad { continue }
            if isClosed { dislike *= 4 }
            let own = Way(dislike: dislike, isRoad: isRoad, isClosed: isClosed, isOffGround: way["brunnel"] == "bridge" || way["brunnel"] == "tunnel", line: [])
            // The tile itself is in the middle of nine.
            for line in lines {
                for (square, parts) in cut(line, into: Rectangle(z: tile.z, x: -1, y: -1, width: 3, height: 3), edge: OpenMap.edge) {
                    let corner = corner + Point(Double(square % 3 - 1), Double(square / 3 - 1)) * OpenMap.edge
                    for part in parts {
                        var way = own
                        way.line = part.map { corner + $0 }
                        if square == 4 { ways.append(way) } else { outside.append(way) }
                    }
                }
            }
        }
        for place in map["poi"] where place["class"] == "parking" {
            guard case .places(let points) = place.shape else { continue }
            parking += points.map { corner + $0 }
        }
    }

    /// Adds a trail that the map lacks: what of it runs on this tile and farther than about 30 m from every way of the map, and a
    /// step more, so that both meet. Beside a way it is that way, only drawn differently. `line`: with a point every few metres.
    mutating func add(_ line: [Point], tile: Tile) -> [[Point]] {
        let corner = Point(Double(tile.x), Double(tile.y)) * OpenMap.edge, whole = Rectangle(z: tile.z, x: 0, y: 0, width: 1, height: 1)
        let known = Weave((ways + outside).map(\.line))
        var parts: [[Point]] = []
        for piece in cut(line.map { $0 - corner }, into: whole, edge: OpenMap.edge).flatMap(\.pieces) {
            let piece = piece.map { corner + $0 }, isOwn = piece.map { known.near($0, within: 16).isEmpty }
            var from = 0
            while let first = isOwn[from...].firstIndex(of: true) {
                let last = isOwn[first...].firstIndex(of: false) ?? piece.count
                let part = Array(piece[max(first - 1, 0)...min(last, piece.count - 1)])
                if part.length > 25 { parts.append(part) }
                from = last
            }
        }
        ways += parts.map { Way(dislike: 1.2, isRoad: false, line: $0) }
        return parts
    }

    /// Units from a point to the nearest car park or road; a car park is worth 50 more.
    func arrival(at point: Point) -> Double {
        let parked = (parking.map { ($0 - point).length }.min() ?? .infinity) - 50
        return ways.reduce(parked) { near, way in way.isRoad ? min(near, way.line.distance(to: point)) : near }
    }
}

extension [Point] {
    /// The place of the line that is nearest to a point, and how many units away it is.
    func nearest(to point: Point) -> (segment: Int, share: Double, point: Point, far: Double) {
        var best = (segment: 0, share: 0.0, point: Point(0, 0), far: Double.infinity)
        for segment in 0..<Swift.max(count - 1, 0) {
            let (share, at) = point.nearest(on: self[segment], self[segment + 1]), far = (at - point).length
            if far < best.far { best = (segment, share, at, far) }
        }
        return best
    }

    /// Units from the line to a point.
    func distance(to point: Point) -> Double { nearest(to: point).far }
}
