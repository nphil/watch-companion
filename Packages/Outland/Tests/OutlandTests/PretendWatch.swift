import Foundation
import WatchLink
@testable import Outland

/// Outland's side in software: it loads what the plan says, the way `watch/outland/source` does.
struct PretendWatch {
    struct Map: Equatable {
        var id: String, bytes: Int, levels: [(rectangle: Rectangle, through: Int)], name: String

        static func == (a: Map, b: Map) -> Bool { a.id == b.id && a.bytes == b.bytes && a.name == b.name }
    }

    /// A route the plan names.
    struct Wanted: Equatable {
        var key: String, id: String, pieces: Int
    }

    /// A route in its storage, whole or in part.
    struct Stored: Equatable {
        var key: String, pieces: [Data]
    }

    let shelf: MapShelf
    var size = 6000
    /// Outland's build: from 11 on it asks about routes.
    var app = 11
    /// By content.
    var routes: [String: Stored] = [:]
    private(set) var wanted: [Wanted] = []
    private(set) var removedRoutes: [String] = []
    private(set) var largestRouteAnswer = 0
    /// Tiles in its storage.
    var tiles: [Tile: Data] = [:]
    var blocks: [String: Int] = [:]
    private(set) var planned: [Map] = []
    private(set) var removed: [String] = []
    /// The phone says so with its plan.
    private(set) var makesMaps = false
    /// How many maps have close-ups.
    private(set) var closeUps = 0
    private(set) var largestBlock = 0
    /// Bytes of tiles that came in blocks.
    private(set) var loaded = 0

    init(_ shelf: MapShelf) { self.shelf = shelf }

    func ask(_ what: String) -> WebAnswer {
        shelf.answer(WebRequest(id: 1, address: "https://outland.invalid/1/" + what))
    }

    func bytes(_ what: String) -> [UInt8]? {
        guard case .text(let text) = ask(what) else { return nil }
        return Data(base64Encoded: text).map { [UInt8]($0) }
    }

    mutating func askPlan() {
        let have = blocks.map { "\($0.key).\($0.value)" }.joined(separator: ",")
        let held = routes.map { "\($0.key).\($0.value.pieces.count)" }.joined(separator: ",")
        let asked = app >= 11 ? "&routes=\(held)" : ""
        var reader = Reader(bytes("plan?size=\(size)&have=\(have)\(asked)&used=\(tiles.values.reduce(0) { $0 + $1.count })&app=\(app)")!)
        reader.expect("P")
        removed = (0..<reader.number(1)).map { _ in reader.id() }
        for id in removed { blocks[id] = nil }
        planned = (0..<reader.number(1)).map { _ in
            let (id, bytes) = (reader.id(), reader.number(4))
            _ = (reader.number(4), reader.number(4), reader.number(1))
            let levels = (0..<reader.number(1)).map { _ in
                (rectangle: Rectangle(z: reader.number(1), x: reader.number(2), y: reader.number(2),
                                      width: reader.number(2), height: reader.number(2)), through: reader.number(2))
            }
            return Map(id: id, bytes: bytes, levels: levels, name: String(decoding: reader.take(reader.number(1)), as: UTF8.self))
        }
        if app >= 11 {
            removedRoutes = (0..<reader.number(1)).map { _ in reader.id() }
            wanted = (0..<reader.number(1)).map { _ in
                Wanted(key: reader.id(), id: reader.id(), pieces: reader.number(1))
            }
            tidyRoutes()
        }
        closeUps = reader.number(1)
        makesMaps = reader.number(1) == 1
        precondition(reader.isAtEnd)
    }

    /// Removes what the plan says, but an older version only once the newer one is complete.
    private mutating func tidyRoutes() {
        for id in removedRoutes {
            guard let route = routes[id] else { continue }
            let newer = wanted.first { $0.key == route.key && $0.id != id }
            if let newer, routes[newer.id]?.pieces.count != newer.pieces { continue }
            routes[id] = nil
        }
    }

    /// Loads at most `limit` answers of the planned routes. False when nothing is left to load.
    @discardableResult
    mutating func loadRoutes(_ limit: Int = .max) -> Bool {
        var left = limit
        for route in wanted {
            while routes[route.id]?.pieces.count ?? 0 < route.pieces {
                guard left > 0 else { return true }
                left -= 1
                let have = routes[route.id]?.pieces.count ?? 0
                let answer = bytes("route?id=\(route.id)&n=\(have)&size=\(size)")!
                largestRouteAnswer = max(largestRouteAnswer, answer.count)
                var reader = Reader(answer)
                precondition(reader.take(2).elementsEqual([UInt8(ascii: "R"), 2]))
                precondition(reader.number(1) == have)
                let pieces = (0..<reader.number(1)).map { _ in Data(reader.take(reader.number(2))) }
                precondition(reader.isAtEnd && !pieces.isEmpty)
                routes[route.id, default: Stored(key: route.key, pieces: [])].pieces += pieces
            }
        }
        tidyRoutes()
        return false
    }

    /// Loads at most `limit` blocks. False when nothing is left to load.
    @discardableResult
    mutating func load(_ limit: Int = .max) -> Bool {
        var left = limit
        for map in planned {
            let wanted = map.levels.last?.through ?? 0
            while blocks[map.id, default: 0] < wanted {
                guard left > 0 else { return true }
                left -= 1
                keep(bytes("block?map=\(map.id)&n=\(blocks[map.id, default: 0])&size=\(size)")!)
                blocks[map.id, default: 0] += 1
            }
        }
        return false
    }

    mutating func keep(_ block: [UInt8]) {
        largestBlock = max(largestBlock, block.count)
        for (tile, content) in Self.tiles(block) where !content.isEmpty {
            tiles[tile] = content
            loaded += content.count
        }
    }

    static func tiles(_ block: [UInt8]) -> [(Tile, Data)] {
        var reader = Reader(block)
        reader.expect("T")
        defer { precondition(reader.isAtEnd) }
        return (0..<reader.number(1)).map { _ in
            let (zoom, x, y) = (reader.number(1), reader.number(2), reader.number(2))
            let tile = Tile(z: zoom & 63, x: x | (zoom >> 6 & 1) << 16, y: y | (zoom >> 7) << 16)
            return (tile, Data(reader.take(reader.number(2))))
        }
    }
}

struct Reader {
    private var bytes: ArraySlice<UInt8>

    init(_ bytes: [UInt8]) { self.bytes = bytes[...] }

    var isAtEnd: Bool { bytes.isEmpty }

    mutating func take(_ count: Int) -> ArraySlice<UInt8> {
        defer { bytes = bytes.dropFirst(count) }
        return bytes.prefix(count)
    }

    mutating func number(_ size: Int) -> Int { take(size).reduce(0) { $0 << 8 | Int($1) } }
    mutating func signed() -> Int { Int(Int16(bitPattern: UInt16(number(2)))) }
    mutating func text() -> String { String(decoding: take(number(1)), as: UTF8.self) }
    mutating func id() -> String { String(format: "%08x", number(4)) }
    mutating func expect(_ kind: Character) { precondition(take(2).elementsEqual([kind.asciiValue!, 1])) }
}

/// A route as the watch reads it from its pieces.
struct ReadRoute {
    struct Part {
        var west: Int, north: Int, width: Int, height: Int, metres: Int
        /// In z16 units.
        var points: [SIMD2<Int>] = []
    }

    struct Mark: Equatable {
        var kind: Int, metres: Int, x: Int, y: Int, name: String
    }

    var metres = 0, up = 0, down = 0
    var name = ""
    var parts: [Part] = []
    var cues: [Mark] = []
    var heights: [Int] = []

    /// The whole line, without the points that pieces share.
    var line: [SIMD2<Int>] {
        parts.enumerated().flatMap { $0.offset == 0 ? $0.element.points[...] : $0.element.points.dropFirst() }
    }

    init(_ pieces: [Data]) {
        var head = Reader([UInt8](pieces[0]))
        (metres, up, down, name) = (head.number(4), head.number(2), head.number(2), head.text())
        parts = (0..<head.number(1)).map { _ in
            Part(west: head.number(4), north: head.number(4), width: head.number(2), height: head.number(2),
                 metres: head.number(4))
        }
        cues = (0..<head.number(1)).map { _ in
            Mark(kind: head.number(1), metres: head.number(4), x: head.number(4), y: head.number(4), name: head.text())
        }
        heights = (0..<head.number(1)).map { _ in head.signed() }
        precondition(head.isAtEnd && pieces.count == parts.count + 1)
        for (index, piece) in pieces.dropFirst().enumerated() {
            var reader = Reader([UInt8](piece))
            var point = SIMD2(reader.number(4), reader.number(4))
            parts[index].points = [point]
            while !reader.isAtEnd {
                point &+= SIMD2(reader.signed(), reader.signed())
                parts[index].points.append(point)
            }
        }
    }
}

/// A made-up map file: `size` bytes on each tile between two corners, on the zoom levels given.
struct MadeUpMap {
    var name = "Test", made = "2026-12-23", id: UInt32 = 0xA1B2_C3D4
    var zooms = 14...16
    /// Columns and rows at zoom 14.
    var columns = 4387...4388, rows = 6470...6471
    var size: (Tile) -> Int = { 40 + ($0.x * 7 + $0.y * 13) % 300 }
    var mark: UInt8 = 1

    func content(_ tile: Tile) -> Data { Data(repeating: mark, count: size(tile)) }

    private var rectangles: [Rectangle] {
        zooms.map { z in
            let scale = 1 << (z - 14)
            return Rectangle(z: z, x: columns.lowerBound * scale, y: rows.lowerBound * scale,
                             width: columns.count * scale, height: rows.count * scale)
        }
    }

    var tiles: [Tile: Data] {
        var all: [Tile: Data] = [:]
        for rectangle in rectangles {
            for index in 0..<rectangle.count {
                let tile = rectangle.tile(at: index), content = content(tile)
                if !content.isEmpty { all[tile] = content }
            }
        }
        return all
    }

    func bytes() -> Data {
        let (west, north) = Self.degrees(Double(columns.lowerBound), Double(rows.lowerBound))
        let (east, south) = Self.degrees(Double(columns.upperBound) + 1, Double(rows.upperBound) + 1)
        let look = [(columns.lowerBound * 4 + 2) * 255, (rows.lowerBound * 4 + 2) * 255, 15]
        let text = Data("""
            {"name":"\(name)","region":"Somewhere","made":"\(made)","bbox":[\(south),\(west),\(north),\(east)],
            "look":\(look),"credits":["Nobody"]}
            """.utf8)
        var directory = Data(), tiles = Data(), rows = Data()
        for rectangle in rectangles {
            rows += [UInt8(rectangle.z), 0]
            for number in [rectangle.x, rectangle.y, rectangle.width, rectangle.height] { rows += Self.big(number, 2) }
            for index in 0..<rectangle.count {
                tiles += content(rectangle.tile(at: index))
                directory += Self.big(tiles.count, 4)
            }
        }
        var out = Data("OUTL".utf8) + [1, 0]
        for part in [Self.big(rectangles.count, 2), Self.big(Int(id), 4), Self.big(text.count, 4), text, rows,
                     directory, tiles] { out += part }
        return out
    }

    func write() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try bytes().write(to: url)
        return url
    }

    private static func big(_ number: Int, _ size: Int) -> Data {
        Data((0..<size).reversed().map { UInt8(truncatingIfNeeded: number >> ($0 * 8)) })
    }

    private static func degrees(_ column: Double, _ row: Double) -> (Double, Double) {
        (column / 16384 * 360 - 180, atan(sinh(.pi * (1 - 2 * row / 16384))) * 180 / .pi)
    }
}
