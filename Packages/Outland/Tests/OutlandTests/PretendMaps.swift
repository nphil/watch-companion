import AppSources
import Foundation
import Synchronization
@testable import Outland

/// The two map services and the U.S. Geological Survey's trails in software: a made-up country that looks the same on
/// every tile.
final class PretendMaps: Web {
    /// What happens to each address before it is answered.
    let trouble = Mutex<@Sendable (String) async throws -> Void>({ _ in })
    let asked = Mutex<[String]>([])
    /// How many were answered at the same time, now and at most.
    let open = Mutex((now: 0, most: 0))
    private let map: @Sendable (Tile) -> [UInt8]
    /// The answer of the official trails to a question; none unless the test has some.
    private let official: @Sendable (URL) -> Data
    /// Nil for flat land.
    private let height: (@Sendable (Point) -> Double)?
    private let pictures = Mutex<[Tile: Data]>([:])
    private static let flat = Data(Picture.bytes { _, _ in 100 })

    /// `height`: metres, at a place in tiles of zoom 13.
    init(map: @escaping @Sendable (Tile) -> [UInt8] = { _ in PretendMaps.country }, height: (@Sendable (Point) -> Double)? = nil,
         official: @escaping @Sendable (URL) -> Data = { _ in Data(#"{"features":[]}"#.utf8) }) {
        self.map = map
        self.height = height
        self.official = official
    }

    func content(of url: URL) async throws -> Data {
        let address = url.absoluteString
        asked.withLock { $0.append(address) }
        open.withLock { $0 = ($0.now + 1, max($0.most, $0.now + 1)) }
        defer { open.withLock { $0.now -= 1 } }
        try await trouble.withLock { $0 }(address)
        if address == OpenSources.map { return Data(#"{"tiles":["https://tiles.example/week/{z}/{x}/{y}.pbf"]}"#.utf8) }
        if url.host() == "partnerships.nationalmap.gov" { return official(url) }
        let numbers = url.deletingPathExtension().path.split(separator: "/").suffix(3).compactMap { Int($0) }
        let tile = Tile(z: numbers[0], x: numbers[1], y: numbers[2])
        if address.hasPrefix("https://tiles.example/week/14/") { return Data(map(tile)) }
        guard address.contains("terrarium/13/") else { throw URLError(.fileDoesNotExist) }
        guard let height else { return Self.flat }
        if let known = pictures.withLock({ $0[tile] }) { return known }
        let picture = Data(Picture.bytes { height(Point(Double(tile.x) + (Double($0) + 0.5) / 256, Double(tile.y) + (Double($1) + 0.5) / 256)) })
        pictures.withLock { $0[tile] = picture }
        return picture
    }

    func file(from _: URL, progress _: @escaping @Sendable (Int) -> Void) async throws -> URL { throw URLError(.unsupportedURL) }

    /// A road from west to east with a sidewalk, a trail from north to south across it, a hamlet and its one house.
    static let country = MadeUpTile()
        .area("building", [:], [[2150, 2100], [2200, 2100], [2200, 2140], [2150, 2140]])
        .line("transportation", ["class": "secondary"], [[0, 2000], [4096, 2000]])
        .line("transportation", ["class": "path", "subclass": "footway"], [[0, 2020], [4096, 2020]])
        .line("transportation", ["class": "path", "subclass": "path"], [[1000, 0], [1100, 4096]])
        .line("transportation_name", ["class": "path", "subclass": "path", "name": "Old Trail"], [[1000, 0], [1100, 4096]])
        .line("transportation_name", ["class": "secondary", "name": "North Main Street"], [[0, 2000], [4096, 2000]])
        .place("place", ["class": "hamlet", "name": "Nowhere"], [2100, 2000])
        .bytes
}

/// Writes a tile of a vector map.
struct MadeUpTile {
    private var layers: [(name: String, features: [(values: [String: String], kind: UInt64, geometry: [UInt64])])] = []

    func line(_ layer: String, _ values: [String: String], _ lines: [[Int]]...) -> MadeUpTile { with(layer, values, 2, lines) }
    func area(_ layer: String, _ values: [String: String], _ rings: [[Int]]...) -> MadeUpTile { with(layer, values, 3, rings) }
    func place(_ layer: String, _ values: [String: String], _ place: [Int]) -> MadeUpTile { with(layer, values, 1, [[place]]) }

    private func with(_ layer: String, _ values: [String: String], _ kind: UInt64, _ parts: [[[Int]]]) -> MadeUpTile {
        var geometry: [UInt64] = [], (x, y) = (0, 0)
        func go(_ point: [Int]) {
            for far in [point[0] - x, point[1] - y] { geometry.append(UInt64(bitPattern: Int64(far << 1 ^ far >> 63))) }
            (x, y) = (point[0], point[1])
        }
        for part in parts {
            geometry.append(1 << 3 | 1)
            go(part[0])
            if part.count > 1 { geometry.append(UInt64(part.count - 1) << 3 | 2) }
            part.dropFirst().forEach(go)
            if kind == 3 { geometry.append(1 << 3 | 7) }
        }
        var next = self
        let index = next.layers.firstIndex { $0.name == layer } ?? next.layers.count
        if index == next.layers.count { next.layers.append((layer, [])) }
        next.layers[index].features.append((values, kind, geometry))
        return next
    }

    var bytes: [UInt8] {
        var out: [UInt8] = []
        for layer in layers {
            // Every value once, as the real ones do it.
            var keys: [String] = [], values: [String] = []
            func index(_ text: String, _ list: inout [String]) -> UInt64 {
                if !list.contains(text) { list.append(text) }
                return UInt64(list.firstIndex(of: text)!)
            }
            var content = Self.part(1, Array(layer.name.utf8))
            for feature in layer.features {
                var pairs: [UInt8] = []
                for (key, value) in feature.values.sorted(by: { $0.key < $1.key }) {
                    pairs += Self.varint(index(key, &keys))
                    pairs += Self.varint(index(value, &values))
                }
                var written = Self.part(2, pairs)
                written += Self.varint(3 << 3)
                written += Self.varint(feature.kind)
                written += Self.part(4, feature.geometry.flatMap(Self.varint))
                content += Self.part(2, written)
            }
            for key in keys { content += Self.part(3, Array(key.utf8)) }
            for value in values {
                // Numbers are numbers there.
                if let number = Double(value) {
                    let bits: [UInt8] = withUnsafeBytes(of: number.bitPattern.littleEndian) { [UInt8]($0) }
                    content += Self.part(4, [UInt8(3 << 3 | 1)] + bits)
                } else {
                    content += Self.part(4, Self.part(1, Array(value.utf8)))
                }
            }
            for number: UInt64 in [5 << 3, 4096, 15 << 3, 2] { content += Self.varint(number) }
            out += Self.part(3, content)
        }
        return out
    }

    static func varint(_ number: UInt64) -> [UInt8] {
        number < 128 ? [UInt8(number)] : [UInt8(number & 127) | 128] + varint(number >> 7)
    }

    static func part(_ number: UInt64, _ content: [UInt8]) -> [UInt8] { varint(number << 3 | 2) + varint(UInt64(content.count)) + content }
}

/// Writes heights as a PNG, each row the next of the five ways that the format knows.
enum Picture {
    static func bytes(channels: Int = 3, _ height: (Int, Int) -> Double) -> [UInt8] {
        var rows: [UInt8] = [], before = [UInt8](repeating: 0, count: 256 * channels)
        for y in 0..<256 {
            let row = (0..<256).flatMap { x -> [UInt8] in
                let value = Int((height(x, y) + 32768) * 256)
                return [UInt8(value >> 16 & 255), UInt8(value >> 8 & 255), UInt8(value & 255)] + [UInt8](repeating: 255, count: channels - 3)
            }
            rows.append(UInt8(y % 5))
            for index in row.indices {
                let left = index < channels ? 0 : Int(row[index - channels]), up = Int(before[index])
                let corner = index < channels ? 0 : Int(before[index - channels]), slope = left + up - corner
                let paeth = [left, up, corner].min { abs(slope - $0) < abs(slope - $1) }!
                rows.append(row[index] &- UInt8([0, left, up, (left + up) / 2, paeth][y % 5]))
            }
            before = row
        }
        var packed: [UInt8] = [0x78, 0x01]
        for start in stride(from: 0, to: rows.count, by: 65535) {
            let part = rows[start..<min(start + 65535, rows.count)], size = UInt16(part.count)
            packed += [start + 65535 >= rows.count ? 1 : 0, UInt8(size & 255), UInt8(size >> 8), UInt8(~size & 255), UInt8(~size >> 8)] + part
        }
        let head: [UInt8] = [0, 0, 1, 0, 0, 0, 1, 0, 8, channels == 3 ? 2 : 6, 0, 0, 0]
        return [0x89, 0x50, 0x4E, 0x47, 13, 10, 26, 10] + chunk("IHDR", head) + chunk("IDAT", packed + [0, 0, 0, 0]) + chunk("IEND", [])
    }

    private static func chunk(_ name: String, _ content: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        out.append(big: UInt32(content.count))
        return out + Array(name.utf8) + content + [0, 0, 0, 0]
    }
}
