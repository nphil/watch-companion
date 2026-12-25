import AppSources
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A place on earth, in degrees.
public struct MapPlace: Equatable, Sendable {
    public var latitude: Double, longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    package init(_ point: Point) {
        longitude = point.x / Self.around * 360 - 180
        latitude = atan(sinh(.pi * (1 - 2 * point.y / Self.around))) * 180 / .pi
    }

    package var point: Point {
        let latitude = min(max(latitude, -85), 85) * .pi / 180
        return Point((longitude + 180) / 360, (1 - asinh(tan(latitude)) / .pi) / 2) * Self.around
    }

    /// Units once around the earth.
    static let around = Double(MapFile.units << MapFile.closestZoom)
}

/// Why there is no map. When its task was cancelled, making one throws a `CancellationError` like everything else.
public enum AreaError: Error, Equatable, Sendable {
    /// No internet, or one of the map services does not answer.
    case unreachable
    /// More than the map service gives away at once.
    case tooLarge
    /// The open maps show nothing there: out at sea.
    case nothingThere
    /// The phone has no room for it.
    case notKept
}

/// Where the open maps are. They are free for any app, need no account, and learn which tiles somebody wants, nothing else.
package enum OpenSources {
    /// Says where the tiles of this week are.
    static let map = "https://tiles.openfreemap.org/planet"
    package static let heights = "https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"
    /// What https://openfreemap.org/tos allows an app for one download that somebody asked for (19 December 2026). It also
    /// wants to know which app it is.
    package static let mostTiles = 3000, mostBytes = 50_000_000, atOnce = 4

    static let mapCredits = [
        "© OpenStreetMap contributors, Open Database License",
        "© OpenMapTiles, OpenFreeMap",
    ]
    package static let credits = mapCredits + [
        """
        Heights: Mapzen Terrain Tiles, with data of the U.S. Geological Survey (3DEP, SRTM, GMTED2010), NOAA (ETOPO1), \
        Copernicus and the European Union (EU-DEM), DigitalGlobe and the National Science Foundation (ArcticDEM), \
        © Commonwealth of Australia (Geoscience Australia) 2017, © offene Daten Österreichs (DGM), Canada (Open Government \
        Licence), INEGI (Mexico, 2016), Land Information New Zealand (Crown copyright 2011), © Kartverket (Norway), \
        © Environment Agency (United Kingdom, 2015)
        """,
    ]

    package static let web: any Web = {
        let app = Bundle.main.infoDictionary ?? [:]
        let name = app["CFBundleName"] as? String ?? "Outland", version = app["CFBundleShortVersionString"] as? String ?? "0"
        let settings = URLSessionConfiguration.ephemeral
        settings.httpAdditionalHeaders = ["User-Agent": "\(name)/\(version) (offline maps for a watch)"]
        settings.httpMaximumConnectionsPerHost = atOnce
        return URLSessionWeb(session: URLSession(configuration: settings))
    }()
}

/// Makes a map of the land around a place out of open data: about ten miles by ten, every zoom level complete to its edge.
struct AreaMaker {
    /// Zoom 12: whole tiles of the farthest zoom level, so that this map fits together with its neighbours.
    let area: Rectangle
    private let place: Point
    private let web: any Web

    init(around place: Point, over web: any Web) {
        (area, self.place, self.web) = (Self.area(around: place), place, web)
    }

    /// The square of tiles with the place nearest to its middle, large enough that every edge is a mile and a half away or
    /// more, in the United States two. Four tiles are enough for that up to Oslo.
    static func area(around place: Point) -> Rectangle {
        let zoom = MapMaker.zooms.lowerBound, edge = Double(MapFile.units << (MapFile.closestZoom - zoom)), all = 1 << zoom
        let kilometres = 40_075 * cos(MapPlace(place).latitude * .pi / 180) / Double(all)
        let count = (2...6).first { Double($0 - 1) / 2 * kilometres >= 2.4 } ?? 6
        let corner = (place / edge - Double(count) / 2).rounded(.toNearestOrAwayFromZero)
        return Rectangle(z: zoom, x: min(max(Int(corner.x), 0), all - count), y: min(max(Int(corner.y), 0), all - count),
                         width: count, height: count)
    }

    /// The map file and the file of its close-ups, and nothing kept of the way there. `progress` gets a share that never
    /// falls.
    func make(progress: @escaping @Sendable (Double) -> Void) async throws -> (map: Data, closeUps: Data) {
        let (tiles, heights) = (area.closer(OpenMap.zoom), area.closer(13)), close = area.closer(MapFile.closeUpZoom)
        let all = tiles.count + heights.count, download = Download(web: web)
        let address = try await download.address(for: all)
        var parts = [OpenMap?](repeating: nil, count: tiles.count)
        var closeUps = [[UInt8]](repeating: [], count: close.count)
        var terrain = Terrain(tilesAcross: heights.width, tilesDown: heights.height)
        var done = 0
        try await download.gather(all) { next -> (bytes: Int, content: Piece) in
            if next < tiles.count {
                let piece = try await download.piece(tiles.tile(at: next), of: address, closeUps: close)
                return (piece.bytes, .map(piece.map, closeUps: piece.closeUps))
            }
            let piece = try await download.height(heights.tile(at: next - tiles.count))
            return (piece.bytes, .heights(piece.heights))
        } take: { index, piece in
            switch piece {
            case .map(let map, let made):
                parts[index] = map
                for (at, content) in made { closeUps[at] = content }
            case .heights(let found):
                let at = index - tiles.count
                terrain.put(found, column: at % (area.width * 2), row: at / (area.width * 2))
            }
            done += 1
            progress(0.85 * Double(done) / Double(all))
        }
        var features = parts.flatMap { $0?.features ?? [] }
        guard !features.isEmpty else { throw AreaError.nothingThere }
        try Task.checkCancellation()
        features += contours(&terrain, isAtSea: parts.contains { $0?.isAtSea ?? false })
        progress(0.9)
        let maker = MapMaker(rectangles: MapMaker.zooms.map { area.closer($0) },
                             usesFeet: Locale.current.measurementSystem == .us)
        let description = description(parts.flatMap { $0?.towns ?? [] }, features)
        let file = try maker.file(features, description)
        let closeFile = try MapMaker.file([close], description) { _ in closeUps }
        progress(1)
        return (file, closeFile)
    }

    /// The file of close-ups for a map that has none, over the land of its closest zoom level. No heights are needed.
    static func closeUps(of map: MapFile, over web: any Web) async throws -> Data {
        let level = map.rectangles[map.rectangles.count - 1], close = level.closer(MapFile.closeUpZoom)
        let by = 1 << (MapFile.closeUpZoom - OpenMap.zoom), (x, y) = (close.x / by, close.y / by)
        let tiles = Rectangle(z: OpenMap.zoom, x: x, y: y, width: (close.x + close.width - 1) / by - x + 1,
                              height: (close.y + close.height - 1) / by - y + 1)
        let download = Download(web: web)
        let address = try await download.address(for: tiles.count)
        var closeUps = [[UInt8]](repeating: [], count: close.count)
        try await download.gather(tiles.count) { next in
            let piece = try await download.piece(tiles.tile(at: next), of: address, closeUps: close)
            return (bytes: piece.bytes, content: piece.closeUps)
        } take: { _, made in
            for (at, content) in made { closeUps[at] = content }
        }
        let info = map.info, bounds = info.bounds
        let description = MapMaker.Description(
            name: info.name, region: info.region, made: info.made,
            bbox: [bounds.south, bounds.west, bounds.north, bounds.east],
            look: [map.look.place.x, map.look.place.y, map.look.zoom], credits: OpenSources.mapCredits, own: info.isOwn)
        return try MapMaker.file([close], description) { _ in closeUps }
    }

    private enum Piece: Sendable {
        case map(OpenMap, closeUps: [(Int, [UInt8])]), heights([Float])
    }

    // MARK: Putting it together

    private func contours(_ terrain: inout Terrain, isAtSea: Bool) -> [Feature] {
        let edge = Double(MapFile.units << (MapFile.closestZoom - 13)), corner = Point(Double(area.x * 2), Double(area.y * 2)) * edge
        var lines: [Int: [[Point]]] = [:]
        // A hundred metres of ring at least; the floor of the sea is of no use to a hiker.
        for (height, line) in terrain.contours(every: 20, shortest: 8) where height > 0 || !isAtSea {
            lines[height, default: []].append(line.map { corner + $0 * edge })
        }
        return lines.sorted { $0.key < $1.key }.map { Feature(kind: .contour, height: Double($0.key), shape: .lines($0.value)) }
    }

    private func description(_ towns: [OpenMap.Town], _ features: [Feature]) -> MapMaker.Description {
        let nearest = towns.sorted { ($0.place - place).length < ($1.place - place).length }
        let peaks = features.compactMap { feature -> (name: String, distance: Double)? in
            guard feature.kind == .peak, let name = feature.name, case .place(let top) = feature.shape else { return nil }
            return (name, (top - place).length)
        }
        let name = nearest.first?.name ?? peaks.min { $0.distance < $1.distance }?.name ?? "Around me"
        let region = [OpenMap.Town.Size.city, .town].lazy.compactMap { size in nearest.first { $0.size == size && $0.name != name } }.first
        let edge = Double(MapFile.units << (MapFile.closestZoom - area.z))
        let first = MapPlace(Point(Double(area.x), Double(area.y)) * edge)
        let last = MapPlace(Point(Double(area.x + area.width), Double(area.y + area.height)) * edge)
        // Near enough for the watch to load what is around the wearer first, and no more than that.
        let near = Double(MapFile.units * 2), look = (place / near).rounded(.down) * near + near / 2
        return MapMaker.Description(
            name: name, region: region?.name ?? "",
            made: Date.now.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()), bbox: [last.latitude, first.longitude, first.latitude, last.longitude],
            look: [Int(look.x), Int(look.y), 15], credits: OpenSources.credits, own: true)
    }
}

extension Rectangle {
    /// The same land at a closer zoom level.
    func closer(_ zoom: Int) -> Rectangle {
        let by = 1 << (zoom - z)
        return Rectangle(z: zoom, x: x * by, y: y * by, width: width * by, height: height * by)
    }
}

/// One download from the map services, within what they allow.
package struct Download: Sendable {
    let web: any Web

    package init(web: any Web) { self.web = web }

    /// Where the tiles of the open map are; not even that is asked for when `count` of them are more than one download gets.
    package func address(for count: Int) async throws -> String {
        guard count <= OpenSources.mostTiles else { throw AreaError.tooLarge }
        struct Index: Decodable { var tiles: [String] }
        let answer = Data(try await get(OpenSources.map))
        guard let address = (try? JSONDecoder().decode(Index.self, from: answer))?.tiles.first else { throw AreaError.unreachable }
        return address
    }

    /// Gets `count` pieces, a few at a time, and hands each to `take` as it comes.
    func gather<Content: Sendable>(_ count: Int,
                                   _ piece: @escaping @Sendable (Int) async throws -> (bytes: Int, content: Content),
                                   take: (Int, Content) -> Void) async throws {
        var bytes = 0
        try await withThrowingTaskGroup(of: (Int, Int, Content).self) { group in
            var waiting = (0..<count).makeIterator()
            func start() {
                guard let next = waiting.next() else { return }
                group.addTask {
                    let got = try await piece(next)
                    return (next, got.bytes, got.content)
                }
            }
            for _ in 0..<OpenSources.atOnce { start() }
            while let (index, size, content) = try await group.next() {
                bytes += size
                guard bytes <= OpenSources.mostBytes else { throw AreaError.tooLarge }
                take(index, content)
                start()
            }
        }
    }

    /// A tile of the open map: what the map shows of it, and the close-ups in `area` that it makes, each with its index
    /// there. The houses are turned into those at once.
    func piece(_ tile: Tile, of address: String,
               closeUps area: Rectangle) async throws -> (bytes: Int, map: OpenMap, closeUps: [(Int, [UInt8])]) {
        let bytes = try await get(address, tile)
        guard var map = OpenMap(bytes, tile: tile) else { throw AreaError.unreachable }
        let by = 1 << (area.z - tile.z), (x, y) = (max(area.x, tile.x * by), max(area.y, tile.y * by))
        let own = Rectangle(z: area.z, x: x, y: y, width: min(area.x + area.width, (tile.x + 1) * by) - x,
                            height: min(area.y + area.height, (tile.y + 1) * by) - y)
        let made = MapMaker.closeUps(of: own, houses: map.takeHouses(), map.features).enumerated()
            .compactMap { index, content in content.isEmpty ? nil : area.index(of: own.tile(at: index)).map { ($0, content) } }
        return (bytes.count, map, made)
    }

    func height(_ tile: Tile) async throws -> (bytes: Int, heights: [Float]) {
        let bytes = try await get(OpenSources.heights, tile)
        guard let heights = Terrain.heights(in: bytes) else { throw AreaError.unreachable }
        return (bytes.count, heights)
    }

    /// Tries three times.
    package func get(_ address: String, _ tile: Tile? = nil) async throws -> [UInt8] {
        let text = tile.map {
            address.replacingOccurrences(of: "{z}", with: "\($0.z)").replacingOccurrences(of: "{x}", with: "\($0.x)")
                .replacingOccurrences(of: "{y}", with: "\($0.y)")
        } ?? address
        guard let url = URL(string: text) else { throw AreaError.unreachable }
        for pause in [0, 500, 2000] {
            if pause > 0 { try await Task.sleep(for: .milliseconds(pause)) }
            if let content = try? await web.content(of: url) { return [UInt8](content) }
            try Task.checkCancellation()
        }
        throw AreaError.unreachable
    }
}
