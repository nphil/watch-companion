import Foundation

/// The bytes of the answers, all numbers with the highest byte first.
enum Message {
    struct Planned {
        var file: MapFile
        /// The zoom levels that belong on the watch, each with the number of blocks until it is there.
        var levels: [(rectangle: Rectangle, through: Int)]
        var bytes: Int
    }

    /// The routes of a plan: what to remove by content, and what belongs on the watch.
    struct Routes {
        var remove: [String]
        var planned: [(key: String, content: String, pieces: Int)]
    }

    static let done: [UInt8] = start("N")

    /// What became of the map that the watch asked for.
    enum Making: Equatable {
        case share(Double), done, failed(AreaError)
    }

    static func area(_ making: Making) -> [UInt8] {
        let state: [UInt8] = switch making {
        case .share(let share): [1, UInt8(min(99, share * 100))]
        case .done: [2, 100]
        case .failed(.unreachable): [3, 1]
        case .failed(.nothingThere): [3, 2]
        case .failed: [3, 3]
        }
        return start("A") + state
    }

    /// `routes`: nil for a watch that did not ask about them. `closeUps`: how many maps have them.
    static func plan(remove: [String], maps: [Planned], routes: Routes?, closeUps: Int) -> [UInt8] {
        var out = start("P")
        append(remove, to: &out)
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
        if let routes {
            append(routes.remove, to: &out)
            out.append(UInt8(min(routes.planned.count, 255)))
            for route in routes.planned.prefix(255) {
                out.append(big: UInt32(route.key, radix: 16) ?? 0)
                out.append(big: UInt32(route.content, radix: 16) ?? 0)
                out.append(UInt8(route.pieces))
            }
        }
        out.append(UInt8(truncatingIfNeeded: closeUps))
        out.append(1)  // this phone makes maps when asked for an `area`
        return out
    }

    /// Ids to remove: how many, then each.
    private static func append(_ ids: [String], to out: inout [UInt8]) {
        out.append(UInt8(min(ids.count, 255)))
        for id in ids.prefix(255) { out.append(big: UInt32(id, radix: 16) ?? 0) }
    }

    static func tiles(_ tiles: [(Tile, Data)]) -> [UInt8] {
        var out = start("T")
        out.reserveCapacity(tiles.reduce(Blocks.header) { $0 + Blocks.tileHeader + $1.1.count })
        out.append(UInt8(tiles.count))
        for (tile, content) in tiles {
            // The 17th bit of column and row, from zoom 17 on, goes with the zoom level.
            out.append(UInt8(tile.z) | UInt8(tile.x >> 16) << 6 | UInt8(tile.y >> 16) << 7)
            out.append(big: UInt16(truncatingIfNeeded: tile.x))
            out.append(big: UInt16(truncatingIfNeeded: tile.y))
            out.append(big: UInt16(content.count))
            out += content
        }
        return out
    }

    /// Pieces of a route from number `from` on: as many as fit into `size` bytes, at least one.
    static func route(_ pieces: [Data], from: Int, size: Int) -> [UInt8] {
        var room = size - 4, count = 0
        for piece in pieces[from...] {
            room -= 2 + piece.count
            if room < 0, count > 0 { break }
            count += 1
        }
        var out = start("R", 2)
        out += [UInt8(from), UInt8(count)]
        for piece in pieces[from..<from + count] {
            out.append(big: UInt16(piece.count))
            out += piece
        }
        return out
    }

    private static func start(_ kind: Character, _ version: UInt8 = 1) -> [UInt8] { [kind.asciiValue ?? 0, version] }
}
