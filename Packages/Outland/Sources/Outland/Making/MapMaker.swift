import AppSources
import Foundation

/// A place in units of the closest zoom level, 255 to a tile: a pixel of the watch there.
package typealias Point = SIMD2<Double>

/// What a map shows, with the numbers the watch knows it by: lines in the order they are drawn, then places.
enum Kind: UInt8, CaseIterable, Sendable {
    case shore, contour, contourIndex, stream, river, track, minorRoad, majorRoad, trail
    /// One of the great hiking trails of a country.
    case longTrail
    /// The outline of a house, only in close-ups.
    case building
    case peak = 20, shelter, campsite, viewpoint, parking, trailhead, spring
    case lineName = 30
}

/// Something out there.
struct Feature: Sendable {
    enum Shape: Sendable {
        case lines([[Point]])
        case place(Point)
    }

    var kind: Kind
    var name: String?
    /// Metres. A contour line has to have it.
    var height: Double?
    var shape: Shape
    /// The line itself comes from elsewhere.
    var isOnlyName = false
    /// The first to go where there is no room.
    var isExtra = false
}

/// Makes a map file out of what is out there. What each zoom level shows, how lines are cut and what goes first where
/// there is no room follows the map maker of the notes repository (`maps/tools/build_map_pack.py`): a test compares the
/// two byte by byte.
struct MapMaker {
    /// Bytes, so that every tile fits into one answer to the watch.
    static let largestTile = 4900
    /// Per tile. A screen shows 14.
    static let mostNames = 40
    /// Points of a line that the watch skips together when they are out of sight.
    static let run = 24
    static let zooms = 12...15
    /// An outline smaller than this in both directions is left out of a close-up.
    static let smallestHouse = 5.0

    /// One per zoom level, from far to near.
    var rectangles: [Rectangle]
    /// Heights in names. Contour lines are in metres everywhere.
    var usesFeet: Bool

    struct Description: Encodable {
        var name: String, region: String, made: String
        /// South, west, north, east.
        var bbox: [Double]
        /// Where to look first: x, y, zoom.
        var look: [Int]
        var credits: [String]
        /// Made on this phone.
        var own: Bool?
    }

    func file(_ features: [Feature], _ description: Description) throws -> Data {
        try Self.file(rectangles, description) { tiles(of: $0, features) }
    }

    /// The file of these rectangles; `content` gives the tiles of each, row by row.
    static func file(_ rectangles: [Rectangle], _ description: Description,
                     _ content: (Rectangle) -> [[UInt8]]) throws -> Data {
        var directory: [UInt8] = [], tiles: [UInt8] = [], rows: [UInt8] = []
        for rectangle in rectangles {
            try Task.checkCancellation()
            // From zoom 17 on a column or row needs a 17th bit.
            rows += [UInt8(rectangle.z), UInt8(rectangle.x >> 16 | (rectangle.y >> 16) << 1)]
            for number in [rectangle.x, rectangle.y, rectangle.width, rectangle.height] {
                rows.append(big: UInt16(truncatingIfNeeded: number))
            }
            for tile in content(rectangle) {
                tiles += tile
                directory.append(big: UInt32(tiles.count))
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let text = try encoder.encode(description)
        var rest = text
        for part in [rows, directory, tiles] { rest.append(contentsOf: part) }
        var start = Array("OUTL".utf8) + [1, 0]
        start.append(big: UInt16(rectangles.count))
        start += SHA256Sum.of(rest).prefix(4)
        start.append(big: UInt32(text.count))
        return Data(start) + rest
    }

    // MARK: One zoom level

    private struct Line {
        var kind: Kind
        var isExtra: Bool
        var points: ArraySlice<SIMD2<UInt8>>

        var bytes: Int { 6 + 2 * points.count }
        var length: Double {
            zip(points, points.dropFirst()).reduce(0) { sum, pair in
                sum + (Point(pair.1) - Point(pair.0)).length
            }
        }
    }

    private struct Name {
        var kind: Kind
        var x: UInt8, y: UInt8
        var text: String

        var bytes: Int { 4 + min(255, text.utf8.count) }
    }

    /// The content of each tile, row by row; empty where there is nothing.
    func tiles(of area: Rectangle, _ features: [Feature]) -> [[UInt8]] {
        let zoom = area.z, scale = 1 / Double(1 << (MapFile.closestZoom - zoom))
        var lines = [[Line]](repeating: [], count: area.count), names = [[Name]](repeating: [], count: area.count)
        for feature in features {
            switch feature.shape {
            case .place(let point):
                guard Self.shows(feature.kind, at: zoom) else { continue }
                let place = point * scale, corner = (place / Self.edge).rounded(.down)
                guard let tile = area.index(of: Tile(z: zoom, x: Int(corner.x), y: Int(corner.y))) else { continue }
                let spot = Self.pixel(place - corner * Self.edge)
                names[tile].append(Name(kind: feature.kind, x: spot.x, y: spot.y, text: label(feature, at: zoom)))
            case .lines(let parts):
                guard let kind = Self.kind(of: feature, at: zoom), !feature.isExtra || zoom == Self.zooms.upperBound
                else { continue }
                let name = Self.names(kind, at: zoom) ? feature.name : nil
                if feature.isOnlyName, name == nil { continue }
                let tolerance = Self.tolerance(kind, at: zoom)
                for part in parts {
                    // Simplified before it is cut, so that both sides of a tile's edge meet.
                    for (tile, pieces) in cut(simplified(part.map { $0 * scale }, tolerance), into: area, edge: Self.edge) {
                        var longest: [SIMD2<UInt8>] = []
                        for piece in pieces {
                            let points = Self.pixels(piece)
                            guard points.count > 1 else { continue }
                            if !feature.isOnlyName { lines[tile] += Self.runs(kind, points, isExtra: feature.isExtra) }
                            if points.count > longest.count { longest = points }
                        }
                        if let name, !longest.isEmpty {
                            let spot = longest[longest.count / 2]
                            names[tile].append(Name(kind: .lineName, x: spot.x, y: spot.y, text: name))
                        }
                    }
                }
            }
        }
        let more = zoom == Self.zooms.upperBound ? namesForClosest(area, features) : []
        return (0..<area.count).map { tile in
            if lines[tile].isEmpty, names[tile].isEmpty { return [] }
            let (kept, texts) = Self.choose(lines[tile], names[tile])
            var out = Self.encode(zoom, kept, texts)
            if !more.isEmpty { Self.add(more[tile], to: &out, with: texts) }
            return out
        }
    }

    /// The line in pieces that the watch can skip.
    private static func runs(_ kind: Kind, _ points: [SIMD2<UInt8>], isExtra: Bool = false) -> [Line] {
        stride(from: 0, to: points.count - 1, by: run - 1).map {
            Line(kind: kind, isExtra: isExtra, points: points[$0..<min($0 + run, points.count)])
        }
    }

    /// What of all this goes into the tile.
    private static func choose(_ lines: [Line], _ names: [Name]) -> ([Line], [Name]) {
        // A line's name once per tile; places before names of lines.
        var seen: Set<String> = [], kept: [Name] = []
        for name in names where name.kind != .lineName {
            seen.insert(name.text)
            kept.append(name)
        }
        for name in names where name.kind == .lineName && seen.insert(name.text).inserted { kept.append(name) }
        kept = Array(kept.prefix(mostNames))
        var room = largestTile - 7 - kept.reduce(0) { $0 + $1.bytes }
        if lines.reduce(0, { $0 + $1.bytes }) <= room { return (lines, kept) }
        let sorted = lines.enumerated().map { (line: $1, rank: importance($1), length: $1.length, index: $0) }
            .sorted { ($0.rank, -$0.length, $0.index) < ($1.rank, -$1.length, $1.index) }
        var chosen: [Line] = []
        for entry in sorted {
            room -= entry.line.bytes
            if room < 0 { break }
            chosen.append(entry.line)
        }
        return (chosen, kept)
    }

    private static func encode(_ zoom: Int, _ lines: [Line], _ names: [Name]) -> [UInt8] {
        var out: [UInt8] = [UInt8(ascii: "W"), 2, UInt8(zoom)]
        out.reserveCapacity(7 + lines.reduce(0) { $0 + $1.bytes } + names.reduce(0) { $0 + $1.bytes })
        out.append(big: UInt16(lines.count))
        for kind in Kind.shore.rawValue...Kind.building.rawValue {
            for line in lines where line.kind.rawValue == kind {
                var (low, high) = (SIMD2<UInt8>(repeating: 255), SIMD2<UInt8>(repeating: 0))
                for point in line.points {
                    low = pointwiseMin(low, point)
                    high = pointwiseMax(high, point)
                }
                out += [kind, UInt8(line.points.count), low.x, low.y, high.x, high.y]
                for point in line.points { out += [point.x, point.y] }
            }
        }
        append(names, to: &out)
        return out
    }

    private static func append(_ names: [Name], to out: inout [UInt8]) {
        out.append(big: UInt16(names.count))
        for name in names {
            let text = name.text.utf8.prefix(255)
            out += [name.kind.rawValue, name.x, name.y, UInt8(text.count)]
            out += text
        }
    }

    // MARK: Names for the closest zoom level, which shows the tiles of the one before enlarged

    /// One name of each line per quarter of a tile.
    private func namesForClosest(_ area: Rectangle, _ features: [Feature]) -> [[Name]] {
        let wide = Rectangle(z: area.z + 1, x: area.x * 2, y: area.y * 2, width: area.width * 2, height: area.height * 2)
        var names = [[Name]](repeating: [], count: area.count), seen = [Set<String>](repeating: [], count: wide.count)
        for feature in features {
            guard case .lines(let parts) = feature.shape, let name = feature.name, Self.namesClosest(feature.kind) else { continue }
            for part in parts {
                for (tile, pieces) in cut(simplified(part, Self.fine), into: wide, edge: Self.edge) {
                    var longest: [SIMD2<UInt8>] = []
                    for piece in pieces {
                        let points = Self.pixels(piece)
                        if points.count > longest.count { longest = points }
                    }
                    guard longest.count > 1, seen[tile].insert(name).inserted else { continue }
                    let spot = longest[longest.count / 2], (row, column) = tile.quotientAndRemainder(dividingBy: wide.width)
                    names[row / 2 * area.width + column / 2].append(
                        Name(kind: .lineName, x: UInt8((column % 2 * 255 + Int(spot.x)) / 2),
                             y: UInt8((row % 2 * 255 + Int(spot.y)) / 2), text: name))
                }
            }
        }
        return names
    }

    /// Those of `more` that the tile's own names leave a quarter without, as far as there is room.
    private static func add(_ more: [Name], to out: inout [UInt8], with names: [Name]) {
        func quarter(_ name: Name) -> String { "\(name.x > 127)\(name.y > 127)\(name.text)" }
        let there = Set(names.filter { $0.kind == .lineName }.map(quarter))
        var room = largestTile - out.count - 2, kept: [Name] = []
        for name in more {
            room -= name.bytes
            if room >= 0, kept.count < mostNames, !there.contains(quarter(name)) { kept.append(name) }
        }
        if !kept.isEmpty { append(kept, to: &out) }
    }

    // MARK: Close-ups

    /// The content of each tile of `area` (zoom 17), row by row: the outlines of the houses and the names of the lines. The
    /// lines themselves the watch draws from the tiles of the closest zoom level before.
    static func closeUps(of area: Rectangle, houses: [[Point]], _ features: [Feature]) -> [[UInt8]] {
        let scale = Double(1 << (area.z - MapFile.closestZoom))
        var lines = [[Line]](repeating: [], count: area.count)
        for house in houses {
            let ring = house.map { $0 * scale }
            let size = ring.reduce(ring[0], pointwiseMax) - ring.reduce(ring[0], pointwiseMin)
            guard size.max() >= smallestHouse else { continue }
            // Cut as a line, so that nothing is drawn along a tile's edge.
            for (tile, pieces) in cut(simplified(ring, fine), into: area, edge: edge) {
                for piece in pieces { lines[tile] += runs(.building, pixels(piece)) }
            }
        }
        // Each name once per tile, on the longest piece of its lines there.
        var names = [[Name]](repeating: [], count: area.count), lengths = [[Double]](repeating: [], count: area.count)
        for feature in features {
            guard case .lines(let parts) = feature.shape, let text = feature.name, namesClosest(feature.kind) else { continue }
            for part in parts {
                for (tile, pieces) in cut(simplified(part.map { $0 * scale }, fine), into: area, edge: edge) {
                    for piece in pieces where pixels(piece).count > 1 {
                        let length = piece.length, known = names[tile].firstIndex { $0.text == text }
                        if let known, lengths[tile][known] >= length { continue }
                        let spot = pixel(middle(of: piece, length))
                        let name = Name(kind: .lineName, x: spot.x, y: spot.y, text: text)
                        if let known {
                            (names[tile][known], lengths[tile][known]) = (name, length)
                        } else {
                            names[tile].append(name)
                            lengths[tile].append(length)
                        }
                    }
                }
            }
        }
        return (0..<area.count).map { tile in
            if lines[tile].isEmpty, names[tile].isEmpty { return [] }
            let (kept, texts) = choose(lines[tile], names[tile])
            return encode(area.z, kept, texts)
        }
    }

    /// Halfway along the line.
    private static func middle(of line: [Point], _ length: Double) -> Point {
        var left = length / 2
        for (from, to) in zip(line, line.dropFirst()) {
            let step = (to - from).length
            if step >= left, step > 0 { return from + (to - from) * (left / step) }
            left -= step
        }
        return line[line.count - 1]
    }

    // MARK: What each zoom level shows

    private static let edge = Double(MapFile.units)
    /// Half a pixel of the watch.
    private static let fine = 0.5

    /// Metres from one contour line to the next. Every fifth is an index line.
    private static func step(at zoom: Int) -> Int { [12: 200, 13: 100, 14: 40][zoom] ?? 20 }

    /// What the line is drawn as; nil when this zoom level leaves it out.
    private static func kind(of feature: Feature, at zoom: Int) -> Kind? {
        switch feature.kind {
        case .contour, .contourIndex:
            let height = Int((feature.height ?? 0).rounded()), step = step(at: zoom)
            return height % step != 0 ? nil : height % (step * 5) == 0 ? .contourIndex : .contour
        case .longTrail, .majorRoad, .river, .shore: return feature.kind
        case .trail, .minorRoad: return zoom >= 13 ? feature.kind : nil
        case .track, .stream: return zoom >= 14 ? feature.kind : nil
        default: return nil
        }
    }

    private static func shows(_ place: Kind, at zoom: Int) -> Bool {
        switch place {
        case .peak: true
        case .shelter, .campsite, .spring: zoom >= 14
        default: zoom >= 15
        }
    }

    private static func names(_ line: Kind, at zoom: Int) -> Bool {
        switch line {
        case .longTrail: zoom >= 13
        case .trail, .river: zoom >= 14
        case .majorRoad, .minorRoad: zoom >= 15
        default: false
        }
    }

    private static func namesClosest(_ line: Kind) -> Bool { names(line, at: 15) || line == .track }

    /// Contour lines are smooth, and there are many.
    private static func tolerance(_ kind: Kind, at zoom: Int) -> Double {
        kind == .contour || kind == .contourIndex ? [12: 2, 13: 1.5, 14: 1.5][zoom] ?? 1 : fine
    }

    /// The lowest stays longest.
    private static func importance(_ line: Line) -> Int {
        let order: [Kind] = [.longTrail, .trail, .majorRoad, .river, .shore, .minorRoad, .track, .contourIndex, .stream, .contour]
        return line.isExtra ? order.count : order.firstIndex(of: line.kind) ?? order.count
    }

    private func label(_ place: Feature, at zoom: Int) -> String {
        guard place.kind == .peak, zoom >= 14, let height = place.height else { return place.name ?? "" }
        let number = Int((usesFeet ? height * 3.28084 : height).rounded(.toNearestOrEven))
        let digits = number < 1000 ? "\(number)" : "\(number / 1000),\(String(format: "%03d", number % 1000))"
        return [place.name ?? "", digits + (usesFeet ? "'" : " m")].filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func pixel(_ point: Point) -> SIMD2<UInt8> {
        SIMD2<UInt8>(point.rounded(.toNearestOrEven).clamped(lowerBound: Point(repeating: 0), upperBound: Point(repeating: 255)))
    }

    private static func pixels(_ line: [Point]) -> [SIMD2<UInt8>] {
        var out: [SIMD2<UInt8>] = []
        out.reserveCapacity(line.count)
        for point in line {
            let next = pixel(point)
            if out.last != next { out.append(next) }
        }
        return out
    }
}

// MARK: Lines

extension Point {
    package var length: Double { (x * x + y * y).squareRoot() }
}

/// Without the points nobody misses: what is left stays within `tolerance` of the line (Douglas and Peucker).
func simplified(_ line: [Point], _ tolerance: Double) -> [Point] {
    guard line.count > 2 else { return line }
    var keep = [Bool](repeating: false, count: line.count)
    keep[0] = true
    keep[line.count - 1] = true
    var open = [(0, line.count - 1)]
    while let (first, last) = open.popLast() {
        let from = line[first], along = line[last] - from, length = along.length
        var most = -1.0, farthest = first
        for index in first + 1..<last {
            let off = line[index] - from
            let distance = length > 0 ? abs(along.y * off.x - along.x * off.y) / length : off.length
            if distance > most { (most, farthest) = (distance, index) }
        }
        if most > tolerance {
            keep[farthest] = true
            open.append((first, farthest))
            open.append((farthest, last))
        }
    }
    return line.indices.filter { keep[$0] }.map { line[$0] }
}

/// Cuts a line along the tiles it runs through, `edge` units each. The pieces come in units of their tile, the tiles in the
/// order the line reaches them.
package func cut(_ line: [Point], into area: Rectangle, edge: Double) -> [(tile: Int, pieces: [[Point]])] {
    var tiles: [(tile: Int, pieces: [[Point]])] = [], reached: [Int] = []
    guard line.count > 1 else { return tiles }
    for index in 1..<line.count {
        let from = line[index - 1], to = line[index]
        let low = (pointwiseMin(from, to) / edge).rounded(.down), high = (pointwiseMax(from, to) / edge).rounded(.down)
        for x in stride(from: max(area.x, Int(low.x)), through: min(area.x + area.width - 1, Int(high.x)), by: 1) {
            for y in stride(from: max(area.y, Int(low.y)), through: min(area.y + area.height - 1, Int(high.y)), by: 1) {
                let corner = Point(Double(x), Double(y)) * edge
                guard let (start, end) = inside(from - corner, to - corner, edge) else { continue }
                let tile = (y - area.y) * area.width + x - area.x
                guard let at = tiles.lastIndex(where: { $0.tile == tile }) else {
                    tiles.append((tile, [[start, end]]))
                    reached.append(index)
                    continue
                }
                // Goes on where the segment before ended, unless the line left the tile in between.
                let last = tiles[at].pieces.count - 1
                if reached[at] == index - 1, let before = tiles[at].pieces[last].last, (before - start).length < 1e-6 {
                    tiles[at].pieces[last].append(end)
                } else {
                    tiles[at].pieces.append([start, end])
                }
                reached[at] = index
            }
        }
    }
    return tiles
}

/// The part of a segment within a square from 0 to `edge` (Liang and Barsky).
private func inside(_ from: Point, _ to: Point, _ edge: Double) -> (Point, Point)? {
    let along = to - from
    var (start, end) = (0.0, 1.0)
    for (step, room) in [(-along.x, from.x), (along.x, edge - from.x), (-along.y, from.y), (along.y, edge - from.y)] {
        if step == 0 {
            if room < 0 { return nil }
        } else if step < 0 {
            let share = room / step
            if share > end { return nil }
            start = max(start, share)
        } else {
            let share = room / step
            if share < start { return nil }
            end = min(end, share)
        }
    }
    return (from + along * start, from + along * end)
}

// MARK: Bytes

extension [UInt8] {
    mutating func append(big value: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }
}
