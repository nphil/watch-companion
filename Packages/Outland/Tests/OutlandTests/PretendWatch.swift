import Foundation
import WatchLink
@testable import Outland

/// Outland's side in software: it loads what the plan says, the way `watch/outland/source` does.
struct PretendWatch {
    struct Map: Equatable {
        var id: String, bytes: Int, levels: [(rectangle: Rectangle, through: Int)], name: String

        static func == (a: Map, b: Map) -> Bool { a.id == b.id && a.bytes == b.bytes && a.name == b.name }
    }

    let shelf: MapShelf
    var size = 6000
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
        var reader = Reader(bytes("plan?size=\(size)&have=\(have)&used=\(tiles.values.reduce(0) { $0 + $1.count })&app=2")!)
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
        closeUps = reader.number(1)
        makesMaps = reader.number(1) == 1
        precondition(reader.isAtEnd)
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
    mutating func id() -> String { String(format: "%08x", number(4)) }
    mutating func expect(_ kind: Character) { precondition(take(2).elementsEqual([kind.asciiValue!, 1])) }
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
            "look":\(look),"credits":["Nobody"],"route":{"name":"Way","points":[100000,200000,100010,199990,100400,199000]}}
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
