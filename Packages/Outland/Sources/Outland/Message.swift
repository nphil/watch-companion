import Foundation

/// The bytes of the answers, all numbers with the highest byte first.
enum Message {
    struct Planned {
        var file: MapFile
        /// The zoom levels that belong on the watch, each with the number of blocks until it is there.
        var levels: [(rectangle: Rectangle, through: Int)]
        var bytes: Int
    }

    static let done: [UInt8] = start("N")

    static func plan(remove: [String], maps: [Planned]) -> [UInt8] {
        var out = start("P")
        out.append(UInt8(min(remove.count, 255)))
        for id in remove.prefix(255) { out.append(big: UInt32(id, radix: 16) ?? 0) }
        out.append(UInt8(min(maps.count, 255)))
        for map in maps.prefix(255) {
            out.append(big: UInt32(map.file.info.id, radix: 16) ?? 0)
            out.append(big: UInt32(map.bytes))
            out.append(big: UInt32(map.file.look.place.x))
            out.append(big: UInt32(map.file.look.place.y))
            out.append(UInt8(map.file.look.zoom))
            out.append(UInt8(map.levels.count))
            for (rectangle, through) in map.levels {
                out.append(UInt8(rectangle.z))
                for number in [rectangle.x, rectangle.y, rectangle.width, rectangle.height, through] {
                    out.append(big: UInt16(number))
                }
            }
            // Whole characters only.
            var name = map.file.info.name
            while name.utf8.count > 40 { name.removeLast() }
            out.append(UInt8(name.utf8.count))
            out += name.utf8
        }
        return out
    }

    static func tiles(_ tiles: [(Tile, Data)]) -> [UInt8] {
        var out = start("T")
        out.reserveCapacity(tiles.reduce(Blocks.header) { $0 + Blocks.tileHeader + $1.1.count })
        out.append(UInt8(tiles.count))
        for (tile, content) in tiles {
            out.append(UInt8(tile.z))
            out.append(big: UInt16(tile.x))
            out.append(big: UInt16(tile.y))
            out.append(big: UInt16(content.count))
            out += content
        }
        return out
    }

    /// Nil when there is none.
    static func route(_ route: [MapFile.Place]) -> [UInt8]? {
        guard let first = route.first else { return nil }
        var out = start("R")
        out.append(big: UInt16(route.count))
        out.append(big: UInt32(first.x))
        out.append(big: UInt32(first.y))
        for (from, to) in zip(route, route.dropFirst()) {
            out.append(big: Int16(clamping: to.x - from.x))
            out.append(big: Int16(clamping: to.y - from.y))
        }
        return out
    }

    private static func start(_ kind: Character) -> [UInt8] { [kind.asciiValue ?? 0, 1] }
}

private extension [UInt8] {
    mutating func append(big value: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
}
