import AppSources
import Foundation
import Synchronization
import Testing
import WatchLink
@testable import Outland

struct MapMakerTests {
    /// The map maker of the notes repository wrote `tiny.outmap` from `tiny.geojson`. This one has to come to the same, byte
    /// by byte.
    @Test func makesWhatTheOtherMapMakerMakes() throws {
        struct Collection: Decodable {
            struct Feature: Decodable {
                struct Properties: Decodable { var kind: String, name: String?, ele: Double? }
                struct Geometry: Decodable {
                    var isPlace: Bool, points: [[Double]]

                    private enum CodingKeys: CodingKey { case type, coordinates }

                    init(from decoder: any Decoder) throws {
                        let values = try decoder.container(keyedBy: CodingKeys.self)
                        isPlace = try values.decode(String.self, forKey: .type) == "Point"
                        points = isPlace ? [try values.decode([Double].self, forKey: .coordinates)]
                            : try values.decode([[Double]].self, forKey: .coordinates)
                    }
                }
                var properties: Properties, geometry: Geometry
            }
            var features: [Feature]
        }
        let kinds: [String: Kind] = ["trail_at": .longTrail, "trail": .trail, "road_major": .majorRoad, "stream": .stream,
                                     "peak": .peak, "shelter": .shelter, "contour": .contour]
        let source = try #require(Bundle.module.url(forResource: "tiny", withExtension: "geojson"))
        let features = try JSONDecoder().decode(Collection.self, from: Data(contentsOf: source)).features.map { feature in
            let points = feature.geometry.points.map { MapPlace(latitude: $0[1], longitude: $0[0]).point }
            let kind = try #require(kinds[feature.properties.kind])
            return Feature(kind: kind, name: kind == .longTrail ? "AT" : feature.properties.name, height: feature.properties.ele,
                           shape: feature.geometry.isPlace ? .place(points[0]) : .lines([points]))
        }
        let file = try MapFile(try #require(Bundle.module.url(forResource: "tiny", withExtension: "outmap")))
        let maker = MapMaker(rectangles: file.rectangles, usesFeet: true)
        for rectangle in file.rectangles {
            for (index, tile) in maker.tiles(of: rectangle, features).enumerated() {
                #expect(Data(tile) == file.content(of: rectangle.tile(at: index)), "zoom \(rectangle.z), tile \(index)")
            }
        }
    }

    /// A town with more lines than fit: the important ones stay.
    @Test func leavesOutWhatMattersLeast() throws {
        let area = Rectangle(z: 15, x: 100, y: 100, width: 1, height: 1), corner = Point(100, 100) * 510
        func lines(_ kind: Kind, _ count: Int, from: Double, isExtra: Bool = false) -> Feature {
            Feature(kind: kind, name: "\(kind)", shape: .lines((0..<count).map { row in
                (0..<20).map { corner + Point(Double($0) * 25, from + Double(row) * 2 + Double($0 % 2) * 8) }
            }), isExtra: isExtra)
        }
        let features = [lines(.track, 60, from: 10, isExtra: true), lines(.minorRoad, 90, from: 130), lines(.trail, 40, from: 300)]
        let tile = MapMaker(rectangles: [area], usesFeet: true).tiles(of: area, features)[0]
        #expect(tile.count <= MapMaker.largestTile && tile.count > MapMaker.largestTile - 100)
        var kinds: [UInt8: Int] = [:], at = 5
        for _ in 0..<Int(tile[3]) << 8 | Int(tile[4]) {
            kinds[tile[at], default: 0] += 1
            at += 6 + 2 * Int(tile[at + 1])
        }
        #expect(kinds[Kind.trail.rawValue] == 40 && kinds[Kind.minorRoad.rawValue]! > 50 && kinds[Kind.track.rawValue] == nil)
    }

    @Test func writesAFileThatTheShelfReads() throws {
        let rectangles = [Rectangle(z: 14, x: 8000, y: 6000, width: 2, height: 2), Rectangle(z: 15, x: 16000, y: 12000, width: 4, height: 4)]
        let corner = Point(8000, 6000) * 1020
        let peak = Feature(kind: .peak, name: "Höhe", height: 1234.4, shape: .place(corner + 700))
        let way = Feature(kind: .trail, name: "Weg", shape: .lines([[corner + 10, corner + Point(2000, 1500)]]))
        let data = try MapMaker(rectangles: rectangles, usesFeet: false).file([peak, way], .init(
            name: "Hier", region: "", made: "2026-12-24", bbox: [1, 2, 3, 4], look: [8000 * 1020, 6000 * 1020, 15], credits: ["A", "B"], own: true))
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try data.write(to: url)
        let file = try MapFile(url)
        #expect(file.isSound && file.rectangles == rectangles && file.info.isOwn && file.info.name == "Hier" && file.info.credits == ["A", "B"])
        let near = try #require(file.content(of: Tile(z: 15, x: 16001, y: 12001)))
        #expect(near.range(of: Data("Höhe 1,234 m".utf8)) != nil && near.range(of: Data("Weg".utf8)) != nil)
        #expect(file.content(of: Tile(z: 15, x: 16003, y: 12000)) == Data())
    }
}

struct InflateTests {
    @Test(arguments: [
        ("eAELLVAoyUhVyMjMyVFIzEtRSMkvz4OL6Cjkl6UWgblFmSAWSEVJRlF+aXoGWLQ8Pz+lWE8hdNAYAgCwzkkt",
         String(repeating: "Up the hill and down the hill, over the river and through the woods. ", count: 3)),
        ("eAEBPADD/1VwIHRoZSBoaWxsIGFuZCBkb3duIHRoZSBoaWxsLCBvdmVyIHRoZSByaXZlciBhbmQgdGhyb3VnaCB0aIGlFWY=",
         "Up the hill and down the hill, over the river and through th"),
        ("eNrtwaEBAAAIA6Adq3X/R98wAAkAAPDddg4OKgE4", String(repeating: "\0", count: 3000) + "end"),
        ("eNp90MENwjAURMFWfgmBwO66nEQy4mBhCSzRfjp457lNa3XOtUb/1XzV2fu35qfWu9f/GKNamM0s5ifzg3lnvjPfmDfk8Fp4LbwWXguvhdfCa+G18Fp4zb"
            + "xmXjOvmdfMa+Y185p5zbxmXhOvidfEa+I18Zp4TbwmXhOuXSHVmvw=",
         (61...99).reversed().map { "\($0) bottles of beer on the wall" }.joined(separator: " ")),
    ])
    func unpacks(packed: String, text: String) throws {
        let bytes = [UInt8](try #require(Data(base64Encoded: packed)))
        #expect(Inflate.zlib(bytes, size: text.utf8.count) == Array(text.utf8))
        // Another size than promised, or cut off: refused, never a crash.
        #expect(Inflate.zlib(bytes, size: text.utf8.count - 1) == nil && Inflate.zlib(bytes, size: text.utf8.count + 1) == nil)
        for count in 0..<bytes.count - 5 { #expect(Inflate.zlib(Array(bytes[..<count]), size: text.utf8.count) == nil) }
        var numbers = SystemRandomNumberGenerator()
        for _ in 0..<2000 {
            var bad = bytes
            bad[.random(in: 2..<bad.count, using: &numbers)] = .random(in: 0...255, using: &numbers)
            _ = Inflate.zlib(bad, size: text.utf8.count)
        }
    }
}

struct TerrainTests {
    /// A mountain like a cone, 500 m high: circles, each at its distance from the top.
    @Test(arguments: [3, 4]) func drawsContourLines(channels: Int) throws {
        var terrain = Terrain(tilesAcross: 2, tilesDown: 2)
        for (column, row) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
            let picture = Picture.bytes(channels: channels) { x, y in
                500 - 2.5 * (Point(Double(column * 256 + x), Double(row * 256 + y)) + 0.5 - 256).length
            }
            terrain.put(try #require(Terrain.heights(in: picture)), column: column, row: row)
        }
        let lines = terrain.contours(every: 20, shortest: 8)
        let circles = lines.filter { $0.height > 0 }
        // The last below the top is 480 m; the sides of the square are 640 m down from it.
        #expect(circles.count == 24 && circles.allSatisfy { $0.line.first == $0.line.last })
        for (height, line) in circles {
            for point in line { #expect(abs((point * 256 - 256).length - Double(500 - height) / 2.5) < 0.1) }
        }
        // Farther out they reach the edge: four corners each.
        let corners = lines.filter { $0.height < -160 }
        #expect(!corners.isEmpty && corners.allSatisfy { $0.line.first != $0.line.last })
        #expect(Dictionary(grouping: corners, by: \.height).values.allSatisfy { $0.count == 4 })
    }

    @Test func refusesOtherPictures() {
        let good = Picture.bytes { _, _ in 0 }
        #expect(Terrain.heights(in: good)?.allSatisfy { $0 == 0 } == true)
        #expect(Terrain.heights(in: []) == nil && Terrain.heights(in: Array("<html>".utf8)) == nil)
        for count in [8, 33, 60, good.count / 2] { #expect(Terrain.heights(in: Array(good[..<count])) == nil) }
        var interlaced = good
        interlaced[28] = 1
        #expect(Terrain.heights(in: interlaced) == nil)
    }
}

struct OpenMapTests {
    private let tile = Tile(z: 14, x: 4387, y: 6471)

    private func read(_ content: MadeUpTile) throws -> OpenMap { try #require(OpenMap(content.bytes, tile: tile)) }

    private func length(_ kind: Kind, _ map: OpenMap) -> Double {
        map.features.filter { $0.kind == kind && !$0.isOnlyName }.reduce(0) { sum, feature in
            guard case .lines(let lines) = feature.shape else { return sum }
            return sum + lines.reduce(0) { $0 + $1.length }
        }
    }

    /// Ten metres are twenty of the tile's 4096 units here.
    @Test func leavesOutSidewalks() throws {
        let road = MadeUpTile().line("transportation", ["class": "tertiary"], [[0, 1000], [4096, 1000]])
        let footway = ["class": "path", "subclass": "footway"]
        let whole = OpenMap.edge
        #expect(length(.trail, try read(road.line("transportation", footway, [[0, 1020], [2000, 1024], [4096, 1018]]))) == 0)
        // A hundred metres off it is a way of its own, and one across the road stays in one piece.
        #expect(abs(length(.trail, try read(road.line("transportation", footway, [[0, 1200], [4096, 1200]]))) - whole) < 1)
        let across = try read(road.line("transportation", footway, [[1000, 0], [1000, 4096]]))
        #expect(abs(length(.trail, across) - whole) < 1)
        #expect(across.features.contains { if case .lines(let lines) = $0.shape { $0.kind == .trail && lines.count == 1 } else { false } })
        // One that leaves the road: only what lies away from it.
        let leaving = try read(road.line("transportation", footway, [[0, 1020], [2048, 1020], [2048, 4096]]))
        #expect(length(.trail, leaving) > whole * 0.7 && length(.trail, leaving) < whole * 0.77)
        // A real trail may run along a road.
        #expect(abs(length(.trail, try read(road.line("transportation", ["class": "path", "subclass": "path"], [[0, 1020], [4096, 1020]]))) - whole) < 1)
    }

    @Test func drawsWhatHasANameOnce() throws {
        let way = [[0, 500], [2000, 700], [4096, 400]]
        let trail = ["class": "path", "subclass": "path"], route = ["route_1_network": "nwn", "route_1_ref": "AT", "route_1_name": "Appalachian Trail"]
        let map = try read(MadeUpTile().line("transportation", trail, way, [[2000, 700], [2000, 3000]])
            .line("transportation_name", trail.merging(route) { $1 }, way))
        #expect(map.features.filter { $0.kind == .longTrail }.map(\.name) == ["AT"])
        #expect(abs(length(.trail, map) - 2300 * OpenMap.edge / 4096) < 3, "only the branch is left")
        let named = try read(MadeUpTile().line("transportation", trail, way)
            .line("transportation_name", trail.merging(["name": "Barrens Trail"]) { $1 }, way))
        #expect(named.features.map(\.name) == ["Barrens Trail"] && named.features.map(\.kind) == [.trail])
    }

    @Test func thinsOutTowns() throws {
        // Streets every hundred metres.
        var town = MadeUpTile()
        for at in stride(from: 0, through: 4096, by: 200) {
            town = town.line("transportation", ["class": "minor"], [[at, 0], [at, 4096]], [[0, at], [4096, at]])
        }
        let more = town.line("transportation", ["class": "service"], [[2050, 2050], [2150, 2150]])
            .line("transportation", ["class": "service", "service": "parking_aisle"], [[2050, 2060], [2150, 2160]])
            .place("poi", ["class": "parking", "subclass": "parking"], [2100, 2100])
        let map = try read(more)
        #expect(map.features.filter(\.isExtra).map(\.kind) == [.track] && !map.features.contains { $0.kind == .parking })
        let country = try read(MadeUpTile().line("transportation", ["class": "service"], [[2050, 2050], [2150, 2150]])
            .place("poi", ["class": "parking", "subclass": "parking"], [2100, 2100]))
        #expect(country.features.map(\.kind) == [.minorRoad, .parking] && !country.features[0].isExtra)
    }

    @Test func keepsRiversOutOfLakes() throws {
        let lake = [[1000, 1000], [3000, 1000], [3000, 3000], [1000, 3000]], island = [[1800, 1800], [1800, 2200], [2200, 2200], [2200, 1800]]
        let map = try read(MadeUpTile().area("water", ["class": "lake"], lake, island)
            .area("water", ["class": "swimming_pool"], [[100, 100], [200, 100], [200, 200]])
            .line("waterway", ["class": "river", "name": "Long River"], [[0, 1500], [1000, 1500], [3000, 1500], [4096, 1500]]))
        #expect(abs(length(.river, map) - (4096 - 2000) * OpenMap.edge / 4096) < 1)
        #expect(abs(length(.shore, map) - (4 * 2000 + 4 * 400) * OpenMap.edge / 4096) < 1)
        #expect(!map.isAtSea)
    }

    @Test func readsPlacesAndNames() throws {
        let map = try read(MadeUpTile().place("mountain_peak", ["class": "peak", "name": "箱根山", "name_int": "Hakoneyama", "ele": "1438"], [100, 100])
            .place("mountain_peak", ["class": "ridge", "name": "Long Ridge"], [200, 100])
            .place("place", ["class": "city", "name": "Big City"], [4000, 4000]).place("place", ["class": "hamlet", "name": "Nowhere"], [10, 10])
            .place("place", ["class": "hamlet", "name": "Next Door"], [-20, 10])
            .place("poi", ["class": "shelter", "subclass": "shelter", "name": "Hut"], [3000, 3000])
            .line("transportation_name", ["class": "motorway", "ref": "12;34", "network": "us-interstate", "name": "Long Road"], [[0, 0], [4096, 10]]))
        #expect(map.features.map(\.name) == ["I 12", "Hakoneyama", "Hut"] && map.features[1].height == 1438)
        #expect(map.towns.map(\.name) == ["Big City", "Nowhere"] && map.towns.map(\.size) == [.city, .part])
        #expect(OpenMap.short("North Garden Avenue Northeast") == "N Garden Ave NE" && OpenMap.short("West Road") == "West Rd"
            && OpenMap.short("Avenue Road") == "Avenue Rd")
    }

    /// Numbers that nobody could have meant.
    @Test func refusesNonsense() throws {
        func road(_ line: [[Int]]) -> MadeUpTile { MadeUpTile().line("transportation", ["class": "minor"], line) }
        #expect(OpenMap(road([[0, 0], [1 << 40, 5]]).bytes, tile: tile) == nil && OpenMap(road([[0, 0], [-1 << 62, 5]]).bytes, tile: tile) == nil)
        for height in ["inf", "nan", "1e300", "-99999"] {
            let map = try read(MadeUpTile().place("mountain_peak", ["class": "peak", "name": "Top", "ele": height], [9, 9])
                .line("transportation", ["class": "minor", "ramp": height], [[0, 0], [90, 90]]))
            #expect(map.features.count == 2 && map.features.allSatisfy { $0.height == nil })
        }
    }

    @Test func survivesDamage() {
        let good = PretendMaps.country
        #expect(OpenMap(good, tile: tile) != nil && OpenMap([], tile: tile) != nil && OpenMap(Array("<html>oops</html>".utf8), tile: tile) == nil)
        for count in 1..<good.count { _ = OpenMap(Array(good[..<count]), tile: tile) }
        var numbers = SystemRandomNumberGenerator()
        for _ in 0..<5000 {
            var bad = good
            for _ in 0..<2 { bad[.random(in: 0..<bad.count, using: &numbers)] = .random(in: 0...255, using: &numbers) }
            _ = OpenMap(bad, tile: tile)
        }
    }
}

struct AreaTests {
    /// Made-up places all over the earth.
    @Test(arguments: [(0, 0), (38.5, -78.4), (-33.9, 151.2), (51.5, -0.1), (64.1, -21.9), (78.2, 15.6), (84.9, 179.99), (-84.9, -179.99)])
    func liesAroundThePlace(latitude: Double, longitude: Double) {
        let place = MapPlace(latitude: latitude, longitude: longitude), area = AreaMaker.area(around: place.point)
        #expect(area.x >= 0 && area.y >= 0 && area.x + area.width <= 4096 && area.y + area.height <= 4096)
        let edge = 255.0 * 16, kilometre = edge / (40_075 * cos(latitude * .pi / 180) / 4096)
        if abs(latitude) < 80 {
            let low = place.point - Point(Double(area.x), Double(area.y)) * edge
            let high = Point(Double(area.x + area.width), Double(area.y + area.height)) * edge - place.point
            #expect(min(low.min(), high.min()) > 2.3 * kilometre, "a mile and a half to every edge")
            if abs(latitude) < 49 { #expect(min(low.min(), high.min()) > 3.2 * kilometre, "and two in the United States") }
        }
        #expect(area.closer(14).count + area.closer(13).count <= (abs(latitude) < 59 ? 80 : 720))
        let back = MapPlace(place.point)
        #expect(abs(back.latitude - latitude) < 1e-6 && abs(back.longitude - longitude) < 1e-6)
    }
}

/// Everything together, with a web made up for it.
struct MakingTests {
    private let place = MapPlace(latitude: 45.005, longitude: 10.006)

    private func desk(_ web: PretendMaps) throws -> (shelf: MapShelf, folder: URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "making-\(UUID().uuidString)")
        return (try MapShelf(folder: folder, web: web), folder)
    }

    private func ask(_ shelf: MapShelf, _ place: MapPlace? = nil) -> [UInt8] {
        let point = (place ?? self.place).point
        return PretendWatch(shelf).bytes("area?x=\(Int(point.x))&y=\(Int(point.y))&app=7") ?? []
    }

    private func settled(_ shelf: MapShelf) async throws {
        while shelf.making != nil { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func makesAMapForTheWatch() async throws {
        let web = PretendMaps(height: { 300 + 200 * sin($0.x * 3) }), (shelf, folder) = try desk(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = try shelf.add(try MadeUpMap().write()), shares = Mutex<[Double]>([])
        let info = try await shelf.make(around: place) { share in shares.withLock { $0.append(share) } }
        #expect(info.isOwn && info.name == "Nowhere" && info.region == "" && info.credits.count == 3)
        #expect(shares.withLock { $0 == $0.sorted() && $0.last == 1 && $0.count > 80 })
        #expect(shelf.maps.map(\.id) == [info.id, old.id] && shelf.maps[0].state == .waiting, "it goes first")
        #expect(web.open.withLock { $0.most } <= 4, "the map service allows no more at once")
        #expect(web.asked.withLock { $0.count } == 1 + 64 + 16)
        var watch = PretendWatch(shelf)
        watch.askPlan()
        watch.load()
        let area = AreaMaker.area(around: place.point), file = try MapFile(folder.appending(path: "\(info.id).outmap"))
        #expect(file.rectangles == (12...15).map { area.closer($0) })
        for rectangle in file.rectangles {
            for index in 0..<rectangle.count {
                let tile = rectangle.tile(at: index)
                #expect(watch.tiles[tile] ?? Data() == file.content(of: tile))
            }
        }
        // The road is in the upper half of each tile of zoom 14, the trail in the left one, contour lines everywhere.
        let near = try #require(watch.tiles[Tile(z: 15, x: area.x * 8, y: area.y * 8)])
        #expect(near.range(of: Data("Old Trail".utf8)) != nil && near.range(of: Data("N Main St".utf8)) != nil)
        #expect(near[near.startIndex + 5] <= Kind.contourIndex.rawValue && watch.makesMaps)
        // The same again is a newer version of it, its neighbour another map of the same name.
        let again = try await shelf.make(around: place)
        #expect(shelf.maps.map(\.id) == [again.id, old.id])
        let beside = try await shelf.make(around: MapPlace(latitude: place.latitude, longitude: place.longitude + 0.2))
        #expect(shelf.maps.map(\.id) == [beside.id, again.id, old.id] && beside.name == again.name)
    }

    @Test func answersTheWatch() async throws {
        let web = PretendMaps(), (shelf, folder) = try desk(web), holds = Mutex(true)
        defer { try? FileManager.default.removeItem(at: folder) }
        web.trouble.withLock { $0 = { _ in while holds.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(2)) } } }
        #expect(PretendWatch(shelf).bytes("plan?size=5000&have=&used=0&app=7")?.last == 1, "the watch may offer it")
        #expect(ask(shelf) == [65, 1, 1, 0] && ask(shelf) == [65, 1, 1, 0] && shelf.making == 0)
        holds.withLock { $0 = false }
        try await settled(shelf)
        #expect(ask(shelf) == [65, 1, 2, 100] && shelf.maps.count == 1 && web.asked.withLock { $0.count } == 81, "made once")
        // It was taken off the watch, and is wanted again.
        shelf.setForWatch(shelf.maps[0].id, false)
        #expect(ask(shelf) == [65, 1, 2, 100] && shelf.maps[0].isForWatch)
        #expect(PretendWatch(shelf).ask("area?x=-5&y=7") == .status(400) && PretendWatch(shelf).ask("area?x=5") == .status(400))
    }

    @Test func saysWhyThereIsNone() async throws {
        let web = PretendMaps(map: { _ in [] }), (shelf, folder) = try desk(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        await #expect(throws: AreaError.nothingThere) { try await shelf.make(around: place) }
        #expect(ask(shelf) == [65, 1, 3, 2])
        web.trouble.withLock { $0 = { _ in throw URLError(.notConnectedToInternet) } }
        #expect(ask(shelf) == [65, 1, 1, 0], "asked again, it is another try")
        try await settled(shelf)
        #expect(ask(shelf) == [65, 1, 3, 1] && shelf.maps.isEmpty)
        // One piece that comes only the second time is no reason to give up.
        let isFirst = Mutex(true)
        let late = PretendMaps(), (other, second) = try desk(late)
        defer { try? FileManager.default.removeItem(at: second) }
        late.trouble.withLock { $0 = { if $0.contains("/14/"), isFirst.withLock({ value in defer { value = false }; return value }) { throw URLError(.timedOut) } } }
        try await other.make(around: place)
        #expect(other.maps.count == 1)
    }

    @Test func staysWithinWhatIsAllowed() async throws {
        // A layer nobody wants, a megabyte on every tile.
        let large = MadeUpTile.part(3, MadeUpTile.part(1, Array("buildings".utf8)) + MadeUpTile.part(9, [UInt8](repeating: 0, count: 1_000_000)))
        let web = PretendMaps(map: { _ in large }), (shelf, folder) = try desk(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        await #expect(throws: AreaError.tooLarge) { try await shelf.make(around: place) }
        #expect(web.asked.withLock { $0.count } < 60)
    }

    @Test func stopsWhenToldTo() async throws {
        let web = PretendMaps(), (shelf, folder) = try desk(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        web.trouble.withLock { $0 = { _ in try await Task.sleep(for: .seconds(60)) } }
        let task = Task { [place] in try await shelf.make(around: place) }
        while shelf.making == nil { try await Task.sleep(for: .milliseconds(2)) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(shelf.making == nil && shelf.maps.isEmpty)
        // Another place takes the turn of the one before.
        let first = Task { [place] in try await shelf.make(around: place) }
        while shelf.making == nil { try await Task.sleep(for: .milliseconds(2)) }
        web.trouble.withLock { $0 = { _ in } }
        let there = try await shelf.make(around: MapPlace(latitude: -10, longitude: 20))
        await #expect(throws: CancellationError.self) { try await first.value }
        #expect(shelf.maps.map(\.id) == [there.id] && shelf.making == nil)
    }

    @Test func namesTheMap() async throws {
        let area = AreaMaker.area(around: place.point).closer(14)
        func name(_ first: MadeUpTile, _ last: MadeUpTile) async throws -> [String] {
            let web = PretendMaps(map: { $0 == area.tile(at: area.count / 2 + 4) ? first.bytes : $0 == area.tile(at: 0) ? last.bytes : [] })
            let (shelf, folder) = try desk(web)
            defer { try? FileManager.default.removeItem(at: folder) }
            let info = try await shelf.make(around: place)
            return [info.name, info.region]
        }
        let road = MadeUpTile().line("transportation", ["class": "minor"], [[0, 0], [500, 500]])
        func town(_ kind: String, _ name: String) -> MadeUpTile { road.place("place", ["class": kind, "name": name], [900, 900]) }
        #expect(try await name(town("suburb", "Hill Side"), town("city", "Big City")) == ["Hill Side", "Big City"])
        // A town across the river is nearer than the city, but it is the city that people know.
        let both = town("suburb", "Hill Side").place("place", ["class": "town", "name": "Over There"], [2000, 900])
        #expect(try await name(both, town("city", "Big City")) == ["Hill Side", "Big City"])
        #expect(try await name(both, road) == ["Hill Side", "Over There"])
        #expect(try await name(road, road.place("mountain_peak", ["class": "peak", "name": "High Top"], [9, 9])) == ["High Top", ""])
        #expect(try await name(road, road) == ["Around me", ""])
    }

    /// Neither a place nor its name in the journal.
    @Test func keepsQuietAboutThePlace() async throws {
        let (shelf, folder) = try desk(PretendMaps())
        defer { try? FileManager.default.removeItem(at: folder) }
        let events = shelf.events()
        try await shelf.make(around: place)
        for await event in events {
            guard case .note(let text) = event else { continue }
            #expect(text.hasPrefix("Made a map: ") && text.hasSuffix(" s") && !text.contains("Nowhere") && !text.contains("45"))
            break
        }
    }
}
