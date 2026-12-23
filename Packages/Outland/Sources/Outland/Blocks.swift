/// The tiles of a map in the order the watch loads them, cut into blocks of at most `size` bytes: zoom level by zoom
/// level from far to near, and in each the tiles around the place to look at first. The same map and size always give
/// the same blocks, so a block's number means the same after a pause of days.
struct Blocks: Sendable {
    static let header = 3
    static let tileHeader = 7

    let tiles: [Tile]
    /// The first tile of each block, and the end.
    let starts: [Int]
    /// Per zoom level: how many blocks it takes until it is there.
    let through: [Int]

    init(of map: MapFile, size: Int) {
        var tiles: [Tile] = [], starts: [Int] = [], through: [Int] = []
        for (row, rectangle) in map.rectangles.enumerated() {
            let scale = 1 << (MapFile.closestZoom - rectangle.z)
            let (x, y) = (map.look.place.x / scale / MapFile.units, map.look.place.y / scale / MapFile.units)
            let level = (0..<rectangle.count).compactMap { index -> (tile: Tile, size: Int, distance: Int, index: Int)? in
                let bytes = map.size(of: index, in: row), tile = rectangle.tile(at: index)
                guard bytes > 0 else { return nil }
                return (tile, bytes, (tile.x - x) * (tile.x - x) + (tile.y - y) * (tile.y - y), index)
            }.sorted { ($0.distance, $0.index) < ($1.distance, $1.index) }
            var room = 0, inBlock = 0
            for entry in level {
                let need = entry.size + Self.tileHeader
                if inBlock == 0 || need > room || inBlock == 255 {
                    starts.append(tiles.count)
                    (room, inBlock) = (size - Self.header, 0)
                }
                tiles.append(entry.tile)
                room -= need
                inBlock += 1
            }
            through.append(starts.count)
        }
        (self.tiles, self.starts, self.through) = (tiles, starts + [tiles.count], through)
    }

    var count: Int { starts.count - 1 }

    subscript(_ number: Int) -> ArraySlice<Tile>? {
        guard (0..<count).contains(number) else { return nil }
        return tiles[starts[number]..<starts[number + 1]]
    }
}
