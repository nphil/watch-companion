import Foundation

/// What a map file says about itself.
public struct MapInfo: Equatable, Sendable, Identifiable {
    /// Made from the content: eight hex digits, the same for the same map on every phone.
    public var id: String
    public var name: String
    public var region: String
    /// The day it was made, `2026-12-23`.
    public var made: String
    /// The size of the file.
    public var bytes: Int
    public var bounds: MapBounds
    /// Whom the data comes from. The app has to show this.
    public var credits: [String]
    /// Made on this phone, not downloaded: there is no newer version of it on offer.
    public var isOwn: Bool

    /// Two versions of the same map. Of those made here, two next to each other may well have the same name.
    func isSameArea(as other: MapInfo) -> Bool {
        isOwn || other.isOwn ? isOwn == other.isOwn && bounds == other.bounds : name == other.name && region == other.region
    }
}

/// Degrees.
public struct MapBounds: Equatable, Sendable {
    public var south, west, north, east: Double
}

public enum MapError: Error, Equatable, Sendable {
    /// Not a map, or cut off on the way.
    case damaged
    /// Made for a newer version of the app.
    case tooNew
    /// The phone has no room for it.
    case notKept
}

/// One square of the map: zoom, column and row as everywhere on the web.
package struct Tile: Hashable, Sendable {
    package var z: Int, x: Int, y: Int

    package init(z: Int, x: Int, y: Int) { (self.z, self.x, self.y) = (z, x, y) }
}

package struct Rectangle: Equatable, Sendable {
    package var z: Int, x: Int, y: Int, width: Int, height: Int

    package init(z: Int, x: Int, y: Int, width: Int, height: Int) {
        (self.z, self.x, self.y, self.width, self.height) = (z, x, y, width, height)
    }

    package var count: Int { width * height }

    func index(of tile: Tile) -> Int? {
        guard tile.z == z, (x..<x + width).contains(tile.x), (y..<y + height).contains(tile.y) else { return nil }
        return (tile.y - y) * width + tile.x - x
    }

    package func tile(at index: Int) -> Tile { Tile(z: z, x: x + index % width, y: y + index / width) }
}

/// An `.outmap` file, read in place: only the parts that are needed ever reach memory. The layout is described in
/// `watch/outland/PHONE.md` of the notes repository.
struct MapFile: Sendable {
    /// In units of the closest zoom level, 255 to a tile.
    struct Place: Equatable, Sendable {
        var x: Int, y: Int
    }

    let info: MapInfo
    /// One per zoom level, from far to near.
    let rectangles: [Rectangle]
    /// Where to look first.
    let look: (place: Place, zoom: Int)

    static let closestZoom = 16
    /// The one zoom level of a file of close-ups.
    static let closeUpZoom = 17
    /// Units along a tile's edge.
    static let units = 255
    private static let everywhere = 0..<units << closestZoom

    private let data: Data
    private let directory: Int
    private let tiles: Int
    /// How many tiles the rectangles before this one have.
    private let before: [Int]

    private struct Description: Decodable {
        var name: String, region: String?, made: String, bbox: [Double], look: [Int], credits: [String]
        var own: Bool?
    }

    /// `isCloseUps`: the file of a map's close-ups instead of a map.
    init(_ url: URL, isCloseUps: Bool = false) throws(MapError) {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped) else { throw .damaged }
        self.data = data
        let start = 16
        guard data.count > start, data.prefix(4).elementsEqual("OUTL".utf8) else { throw .damaged }
        guard data[data.startIndex + 4] == 1 else { throw .tooNew }
        let length = data.big(at: 12, 4), rows = data.big(at: 6, 2)
        directory = start + length + rows * 10
        guard directory <= data.count, !isCloseUps || rows == 1,
              let text = try? JSONDecoder().decode(Description.self, from: data.slice(start, length)),
              text.bbox.count == 4, text.look.count == 3 else { throw .damaged }
        var rectangles: [Rectangle] = [], before: [Int] = [], count = 0
        let zooms = isCloseUps ? Self.closeUpZoom...Self.closeUpZoom : 1...Self.closestZoom
        for row in 0..<rows {
            let at = start + length + row * 10
            let high = data.big(at: at + 1, 1)
            let rectangle = Rectangle(z: data.big(at: at, 1), x: (high & 1) << 16 | data.big(at: at + 2, 2),
                                      y: (high & 2) << 15 | data.big(at: at + 4, 2),
                                      width: data.big(at: at + 6, 2), height: data.big(at: at + 8, 2))
            guard zooms.contains(rectangle.z), rectangle.x + rectangle.width <= 1 << rectangle.z,
                  rectangle.y + rectangle.height <= 1 << rectangle.z else { throw .damaged }
            rectangles.append(rectangle)
            before.append(count)
            count += rectangle.count
        }
        (self.rectangles, self.before, tiles) = (rectangles, before, directory + count * 4)
        guard count > 0, tiles <= data.count, data.big(at: tiles - 4, 4) == data.count - tiles else { throw .damaged }
        info = MapInfo(
            id: String(format: "%08x", data.big(at: 8, 4)), name: text.name, region: text.region ?? "", made: text.made,
            bytes: data.count,
            bounds: MapBounds(south: text.bbox[0], west: text.bbox[1], north: text.bbox[2], east: text.bbox[3]),
            credits: text.credits, isOwn: text.own ?? false)
        guard text.look[..<2].allSatisfy(Self.everywhere.contains), (1...Self.closestZoom).contains(text.look[2])
        else { throw .damaged }
        look = (Place(x: text.look[0], y: text.look[1]), text.look[2])
    }

    /// The directory only ever goes forward. Worth asking once, when the file is new.
    var isSound: Bool {
        var last = 0
        for at in stride(from: directory, to: tiles, by: 4) {
            let end = data.big(at: at, 4)
            guard end >= last, end - last <= Int(UInt16.max) else { return false }
            last = end
        }
        return true
    }

    /// Nil outside of the map; empty where the map has nothing to show.
    func content(of tile: Tile) -> Data? {
        for (row, rectangle) in rectangles.enumerated() {
            if let index = rectangle.index(of: tile) {
                let (from, to) = span(before[row] + index)
                return data.slice(tiles + from, to - from)
            }
        }
        return nil
    }

    func size(of index: Int, in row: Int) -> Int {
        let (from, to) = span(before[row] + index)
        return to - from
    }

    /// All tiles of a zoom level together.
    func size(ofLevel row: Int) -> Int {
        guard rectangles[row].count > 0 else { return 0 }
        return span(before[row] + rectangles[row].count - 1).to - span(before[row]).from
    }

    private func span(_ index: Int) -> (from: Int, to: Int) {
        let at = directory + index * 4
        return (index == 0 ? 0 : data.big(at: at - 4, 4), data.big(at: at, 4))
    }
}

private extension Data {
    /// A number of `size` bytes, the highest first.
    func big(at offset: Int, _ size: Int) -> Int {
        (0..<size).reduce(0) { $0 << 8 | Int(self[startIndex + offset + $1]) }
    }

    func slice(_ offset: Int, _ size: Int) -> Data { self[startIndex + offset..<startIndex + offset + size] }
}
