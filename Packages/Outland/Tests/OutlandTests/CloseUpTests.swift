import Foundation
import Synchronization
import Testing
import WatchLink
@testable import Outland

/// The lines and names of a tile.
private struct Drawn {
    var lines: [(kind: UInt8, points: [SIMD2<Int>])] = []
    var names: [(x: Int, y: Int, text: String)] = []

    init(_ tile: [UInt8]) {
        var reader = Reader(Array(tile.dropFirst(3)))
        for _ in 0..<reader.number(2) {
            let (kind, count) = (UInt8(reader.number(1)), reader.number(1))
            _ = reader.take(4)
            lines.append((kind, (0..<count).map { _ in SIMD2(reader.number(1), reader.number(1)) }))
        }
        for _ in 0..<reader.number(2) {
            let (_, x, y, count) = (reader.number(1), reader.number(1), reader.number(1), reader.number(1))
            names.append((x, y, String(decoding: reader.take(count), as: UTF8.self)))
        }
        precondition(reader.isAtEnd)
    }
}

struct CloseUpMakerTests {
    /// Columns and rows that need their 17th bit.
    private let area = Rectangle(z: 17, x: 70000, y: 80000, width: 2, height: 1)

    /// A place in units of the closest zoom level, given in units of the area's first tile.
    private func at(_ x: Double, _ y: Double) -> Point { (Point(70000, 80000) * 255 + Point(x, y)) / 2 }

    private func house(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> [Point] {
        [at(x, y), at(x + width, y), at(x + width, y + height), at(x, y + height), at(x, y)]
    }

    @Test func cutsHousesWithoutDrawingAlongTheBorder() {
        let tiles = MapMaker.closeUps(of: area, houses: [house(200, 100, 110, 50), house(20, 20, 4, 4)], [])
        for (index, border) in [(0, 255), (1, 0)] {
            let drawn = Drawn(tiles[index])
            #expect(tiles[index].prefix(3).elementsEqual([0x57, 2, 17]) && drawn.names.isEmpty)
            #expect(!drawn.lines.isEmpty && drawn.lines.allSatisfy { $0.kind == Kind.building.rawValue }, "the shed is too small")
            for line in drawn.lines {
                #expect(!zip(line.points, line.points.dropFirst()).contains { $0.x == border && $1.x == border })
            }
            #expect(drawn.lines.allSatisfy { $0.points.first != $0.points.last }, "open where it was cut")
        }
    }

    @Test func namesEachLineOncePerTileOnItsLongestPiece() {
        func way(_ kind: Kind, _ name: String, _ lines: [[Point]]) -> Feature { Feature(kind: kind, name: name, shape: .lines(lines)) }
        let tiles = MapMaker.closeUps(of: area, houses: [], [
            way(.minorRoad, "Elm St", [[at(10, 10), at(30, 10)]]), way(.minorRoad, "Elm St", [[at(10, 90), at(210, 90)]]),
            way(.stream, "Creek", [[at(0, 50), at(500, 50)]]), way(.track, "Lane", [[at(255, 200), at(455, 200)]]),
        ])
        #expect(Drawn(tiles[0]).lines.isEmpty && Drawn(tiles[0]).names.map(\.text) == ["Elm St"])
        #expect(Drawn(tiles[0]).names.first.map { $0.x == 110 && $0.y == 90 } == true)
        #expect(Drawn(tiles[1]).names.map(\.text) == ["Lane"] && Drawn(tiles[1]).names.first?.x == 100)
        #expect(MapMaker.closeUps(of: area, houses: [], []) == [[], []])
    }

    @Test func keepsTheLongestOutlines() {
        let small = (0..<400).map { house(Double($0 % 20) * 12, Double($0 / 20) * 12, 8, 8) }
        let tile = MapMaker.closeUps(of: area, houses: small + [house(10, 10, 200, 200)], [])[0]
        #expect(tile.count <= MapMaker.largestTile && tile.count > MapMaker.largestTile - 100)
        #expect(Drawn(tile).lines.first?.points.count == 5 && Drawn(tile).lines.first?.points[2] == SIMD2(210, 210))
    }

    /// Column and row take 17 bits in the file, in the request and in the answer.
    @Test func handsOverTilesBeyondSixteenBits() throws {
        let desk = try Desk()
        try desk.shelf.add(try MadeUpMap().write())
        let houses = MapMaker.closeUps(of: area, houses: [house(20, 20, 40, 40)], [])
        let file = try MapMaker.file([area], .init(name: "", region: "", made: "2026-12-24", bbox: [1, 2, 3, 4],
                                                   look: [0, 0, 15], credits: [])) { _ in houses }
        let url = desk.folder.appending(path: "a1b2c3d4.close")
        try file.write(to: url)
        #expect(throws: MapError.damaged) { try MapFile(url) }
        #expect(try MapFile(url, isCloseUps: true).rectangles == [area])
        try desk.reopen()
        #expect(desk.shelf.maps.map(\.hasCloseUps) == [true])
        var watch = PretendWatch(desk.shelf)
        watch.askPlan()
        #expect(watch.closeUps == 1)
        let answer = try #require(watch.bytes("tiles?size=5000&t=17.70000.80000,17.4464.14464,17.131071.131071"))
        #expect(answer[2..<8].elementsEqual([3, 17 | 3 << 6, 0x11, 0x70, 0x38, 0x80]), "the low 16 bits and the two above")
        let pieces = PretendWatch.tiles(answer)
        #expect(pieces.map(\.0) == [Tile(z: 17, x: 70000, y: 80000), Tile(z: 17, x: 4464, y: 14464), Tile(z: 17, x: 131_071, y: 131_071)])
        #expect(pieces.map(\.1) == [Data(houses[0]), Data(), Data()])
        for bad in ["17.131072.1", "16.65536.1", "12.1.4096", "18.1.1", "17.-1.1"] {
            #expect(watch.ask("tiles?size=5000&t=\(bad)") == .status(400), "\(bad)")
        }
        desk.shelf.remove("a1b2c3d4")
        #expect(try FileManager.default.contentsOfDirectory(atPath: desk.folder.path) == ["shelf.json"])
    }
}

/// With the web made up for it.
struct CloseUpShelfTests {
    private let place = MapPlace(latitude: 45.005, longitude: 10.006)

    private func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: "close-\(UUID().uuidString)") }

    private func planned(_ shelf: MapShelf) -> Int {
        var watch = PretendWatch(shelf)
        watch.askPlan()
        return watch.closeUps
    }

    private func note(_ events: inout AsyncStream<ShelfEvent>.Iterator, _ start: String) async -> String? {
        while let event = await events.next() {
            if case .note(let text) = event, text.hasPrefix(start) { return text }
        }
        return nil
    }

    /// The first tile of the one house: in the tile of zoom 14 at the corner of the map.
    private var house: String {
        let close = AreaMaker.area(around: place.point).closer(17)
        return "tiles?size=5000&t=17.\(close.x + 4).\(close.y + 4)"
    }

    private func houseBytes(_ shelf: MapShelf) -> Int {
        PretendWatch(shelf).bytes(house).map { PretendWatch.tiles($0)[0].1.count } ?? 0
    }

    @Test func comeWithAMapMadeHere() async throws {
        let web = PretendMaps(), folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = try MapShelf(folder: folder, web: web)
        var events = shelf.events().makeAsyncIterator()
        let info = try await shelf.make(around: place)
        #expect(shelf.maps.map(\.hasCloseUps) == [true] && planned(shelf) == 1 && houseBytes(shelf) > 0)
        #expect(web.asked.withLock { $0.count } == 81, "from the same downloads")
        let text = try #require(await note(&events, "Close-ups: "))
        #expect(text.hasSuffix(" s") && !text.contains("Nowhere"))
        let map = try MapFile(folder.appending(path: "\(info.id).outmap"))
        let close = try MapFile(folder.appending(path: "\(info.id).close"), isCloseUps: true)
        #expect(close.rectangles == [map.rectangles[0].closer(17)] && close.info.id != info.id)
        // The other zoom levels know nothing of houses.
        let other = self.folder()
        defer { try? FileManager.default.removeItem(at: other) }
        let without = PretendMaps(map: { _ in MadeUpTile().line("transportation", ["class": "secondary"], [[0, 2000], [4096, 2000]])
            .line("transportation", ["class": "path", "subclass": "footway"], [[0, 2020], [4096, 2020]])
            .line("transportation", ["class": "path", "subclass": "path"], [[1000, 0], [1100, 4096]])
            .line("transportation_name", ["class": "path", "subclass": "path", "name": "Old Trail"], [[1000, 0], [1100, 4096]])
            .line("transportation_name", ["class": "secondary", "name": "North Main Street"], [[0, 2000], [4096, 2000]])
            .place("place", ["class": "hamlet", "name": "Nowhere"], [2100, 2000]).bytes })
        let second = try MapShelf(folder: other, web: without)
        let plain = try MapFile(other.appending(path: "\(try await second.make(around: place).id).outmap"))
        for rectangle in map.rectangles {
            for index in 0..<rectangle.count {
                #expect(map.content(of: rectangle.tile(at: index)) == plain.content(of: rectangle.tile(at: index)))
            }
        }
        shelf.remove(info.id)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["shelf.json"] && planned(shelf) == 0)
    }

    /// A map from an earlier version, or a downloaded one.
    @Test func comeLaterForAMapWithoutThem() async throws {
        let web = PretendMaps(), folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = try MapShelf(folder: folder, web: web)
        var events = shelf.events().makeAsyncIterator()
        let id = try await shelf.make(around: place).id
        try FileManager.default.removeItem(at: folder.appending(path: "\(id).close"))
        let again = try MapShelf(folder: folder, web: web)
        events = again.events().makeAsyncIterator()
        web.asked.withLock { $0 = [] }
        #expect(planned(again) == 0)
        _ = try #require(await note(&events, "Close-ups: "))
        #expect(planned(again) == 1 && houseBytes(again) > 0 && again.maps.map(\.id) == [id])
        #expect(web.asked.withLock { $0.count == 65 && !$0.contains { $0.contains("terrarium") } }, "no heights")
        _ = planned(again)
        try await Task.sleep(for: .milliseconds(50))
        #expect(web.asked.withLock { $0.count } == 65, "made once")
    }

    @Test func areNotTriedAgainAtOnce() async throws {
        let web = PretendMaps(map: { _ in Array("<html>".utf8) }), folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = try MapShelf(folder: folder, web: web)
        try shelf.add(try MadeUpMap().write())
        var events = shelf.events().makeAsyncIterator()
        #expect(planned(shelf) == 0)
        #expect(try #require(await note(&events, "No close-ups: ")).hasPrefix("No close-ups: unreachable after "))
        let asked = web.asked.withLock { $0.count }
        #expect(planned(shelf) == 0)
        try await Task.sleep(for: .milliseconds(50))
        #expect(web.asked.withLock { $0.count } == asked)
    }

    @Test func goWithAMapRemovedWhileTheyAreMade() async throws {
        let web = PretendMaps(), folder = folder(), holds = Mutex(true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // Answers also after the task was cancelled, as a download that was all but done.
        web.trouble.withLock { $0 = { _ in while holds.withLock({ $0 }) { await Task.yield() } } }
        let shelf = try MapShelf(folder: folder, web: web)
        try shelf.add(try MadeUpMap().write())
        var events = shelf.events().makeAsyncIterator()
        #expect(planned(shelf) == 0)
        while web.asked.withLock({ $0.isEmpty }) { try await Task.sleep(for: .milliseconds(2)) }
        shelf.remove("a1b2c3d4")
        holds.withLock { $0 = false }
        #expect(try #require(await note(&events, "No close-ups: ")).hasPrefix("No close-ups: stopped after "))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["shelf.json"] && planned(shelf) == 0)
    }
}
