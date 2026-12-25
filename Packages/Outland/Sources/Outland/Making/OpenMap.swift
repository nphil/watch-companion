import Foundation

/// What a small map in two colours shows out of one tile of the open map of the world (OpenStreetMap in the schema of
/// openmaptiles.org, zoom 14).
///
/// Half of the work is leaving out: a city has twice as many kilometres of sidewalks as of streets, and nothing in the
/// tiles says that they are sidewalks.
package struct OpenMap {
    package static let zoom = 14
    /// Units along a tile's edge.
    package static let edge = Double(MapFile.units << (MapFile.closestZoom - zoom))

    struct Town: Sendable {
        /// Cities and towns give a region its name, the others are parts of one.
        enum Size: Sendable { case city, town, part }

        var name: String
        var size: Size
        var place: Point
    }

    private(set) var features: [Feature] = []
    private(set) var towns: [Town] = []
    private(set) var isAtSea = false
    /// The outlines of the houses and of their courtyards, for the close-ups.
    private var houses: [[Point]] = []

    /// Of the tile, in units of the closest zoom level.
    private let corner: Point
    /// So many units long.
    private let metre: Double
    /// Per quarter of the tile: whether streets are as close together as in a town.
    private var isTown = [Bool](repeating: false, count: 4)
    private var roads = Neighbours()

    private static let wanted: [String: Set<String>] = [
        "transportation": ["class", "subclass", "service", "brunnel", "access", "ramp"],
        "transportation_name": Set(["class", "subclass", "name", "name:latin", "name_int", "ref", "network"]
            + (1...6).flatMap { ["route_\($0)_network", "route_\($0)_ref", "route_\($0)_name"] }),
        "waterway": ["class", "brunnel", "name", "name:latin", "name_int"],
        "water": ["class", "brunnel", "intermittent"],
        "mountain_peak": ["class", "name", "name:latin", "name_int", "ele"],
        "poi": ["class", "subclass", "name", "name:latin", "name_int"],
        "place": ["class", "name", "name:latin", "name_int"],
        "building": [],
    ]

    /// Nil when the bytes are damaged.
    init?(_ bytes: [UInt8], tile: Tile) {
        guard let map = VectorTile(bytes, wanted: Self.wanted, edge: Self.edge) else { return nil }
        let count = Double(1 << tile.z)
        let latitude = atan(sinh(.pi * (1 - 2 * (Double(tile.y) + 0.5) / count)))
        corner = Point(Double(tile.x), Double(tile.y)) * Self.edge
        metre = count * Self.edge / (40_075_016.7 * cos(latitude))
        houses = map["building"].flatMap { house -> [[Point]] in
            guard case .lines(let rings) = house.shape else { return [] }
            return rings.map { ring in ring.map { corner + $0 } }
        }
        ways(map["transportation"], map["transportation_name"])
        water(map["water"], map["waterway"])
        places(map["mountain_peak"], map["poi"])
        for place in map["place"] {
            guard case .places(let points) = place.shape, let point = points.first, Self.isOnTile(point),
                  let name = Self.name(place) ?? place["name"], let kind = place["class"] else { continue }
            let size: Town.Size
            switch kind {
            case "city": size = .city
            case "town": size = .town
            case "village", "suburb", "hamlet", "neighbourhood", "quarter", "borough": size = .part
            default: continue
            }
            towns.append(Town(name: name, size: size, place: corner + point))
        }
    }

    /// Hands the houses over. A city has hundreds of thousands: nobody is to keep them for a whole map.
    mutating func takeHouses() -> [[Point]] {
        defer { houses = [] }
        return houses
    }

    // MARK: Roads and trails

    /// What sidewalks are among.
    private static let footways: Set = ["footway", "steps", "pedestrian", "cycleway"]

    private mutating func ways(_ ways: [VectorTile.Feature], _ names: [VectorTile.Feature]) {
        var major: [[Point]] = [], minor: [[Point]] = [], service: [[Point]] = [], tracks: [[Point]] = []
        var trails: [[Point]] = [], footways: [[Point]] = [], lengths = [Double](repeating: 0, count: 4)
        for way in ways {
            guard case .lines(let lines) = way.shape, let kind = way["class"] else { continue }
            let isPrivate = way["access"] == "no", isTunnel = way["brunnel"] == "tunnel"
            switch kind {
            case "motorway", "trunk", "primary", "secondary":
                note(lines, sidewalk: 25, &lengths)
                if way["ramp"] == "1" { minor += lines } else { major += lines }
            case "tertiary", "minor":
                note(lines, sidewalk: 16, &lengths)
                minor += lines
            case "service":
                note(lines, sidewalk: 11, &lengths)
                // The ways on somebody's ground: driveways, the lanes of a car park.
                if way["service"] == nil || way["service"] == "alley", !isPrivate, !isTunnel { service += lines }
            case "track", "pier": tracks += lines
            case "path" where !isPrivate && !isTunnel:
                switch way["subclass"] {
                case "corridor", "platform": break
                case let kind? where Self.footways.contains(kind): footways += lines
                default: trails += lines
                }
            default: break
            }
        }
        // Kilometres of streets per square kilometre: 2 to 8 in the country and in large parks, 18 in a suburb, 26 downtown.
        let quarter = Self.edge / 2 / metre / 1000
        isTown = lengths.map { $0 / 1000 / (quarter * quarter) > 11 }

        // What has a name is drawn from the layer of names; the same line comes again without it.
        var long: [(name: String, lines: [[Point]])] = [], named: [(name: String, lines: [[Point]])] = []
        var streetNames: [(kind: Kind, name: String, lines: [[Point]])] = []
        for way in names {
            guard case .lines(let lines) = way.shape, let kind = way["class"] else { continue }
            let route = Self.route(way), name = Self.name(way)
            if let name = route.long { long.append((name, lines)) }
            switch kind {
            case "path" where route.long == nil:
                // The passage between two buildings has a name as well, and no hiker wants to know.
                let isPassage = Self.footways.contains(way["subclass"] ?? "") && lines.reduce(0) { $0 + $1.length } < 250 * metre
                if !isPassage, let name = name ?? route.any { named.append((name, lines)) }
            case "track": if let name = name ?? route.any { streetNames.append((.track, name, lines)) }
            case "motorway", "trunk", "primary", "secondary":
                if let name = Self.roadName(way, kind) { streetNames.append((.majorRoad, name, lines)) }
            case "tertiary", "minor", "service":
                if let name = Self.roadName(way, kind) { streetNames.append((.minorRoad, name, lines)) }
            default: break
            }
        }
        // Where there is no room for all names, that of a through street says more than that of an alley.
        let length = streetNames.map { street in street.lines.reduce(0) { $0 + $1.length } }
        streetNames = streetNames.indices.sorted { (-length[$0], $0) < (-length[$1], $1) }.map { streetNames[$0] }
        // A sidewalk may carry the name of its street.
        let streets = Set(streetNames.map(\.name))
        named.removeAll { streets.contains(Self.short($0.name)) }
        var drawn = Neighbours()
        for path in long + named { path.lines.forEach { drawn.add($0, within: 4 * metre) } }
        func rest(_ lines: [[Point]]) -> [[Point]] {
            drawn.isEmpty ? lines : lines.flatMap { $0.without(drawn, crossing: 8 * metre, shortest: 12 * metre) }
        }
        let walks = rest(footways).flatMap { $0.without(roads, crossing: 50 * metre, shortest: 60 * metre) }
        // Between houses, on a campus: thin, and only from near.
        func isExtra(_ line: [Point]) -> Bool { isInTown(line) && line.length < 500 * metre }

        for path in long { add(.longTrail, path.lines, name: path.name) }
        for path in named { add(.trail, path.lines, name: path.name) }
        add(.trail, rest(trails) + walks.filter { !isExtra($0) })
        add(.track, walks.filter { isExtra($0) && $0.length > 90 * metre }, isExtra: true)
        add(.majorRoad, major)
        add(.minorRoad, minor + service.filter { !isInTown($0) })
        add(.track, service.filter(isInTown), isExtra: true)
        add(.track, tracks)
        for kind in [Kind.majorRoad, .minorRoad, .track] {
            for street in streetNames where street.kind == kind { add(kind, street.lines, name: street.name, isOnlyName: true) }
        }
    }

    /// Where the streets are: for the sidewalks next to them, and for how much of a town this is.
    private mutating func note(_ lines: [[Point]], sidewalk metres: Double, _ lengths: inout [Double]) {
        for line in lines {
            roads.add(line, within: metres * metre)
            for (from, to) in zip(line, line.dropFirst()) where Self.isOnTile((from + to) / 2) {
                lengths[Self.quarter((from + to) / 2)] += (to - from).length / metre
            }
        }
    }

    private func isInTown(_ line: [Point]) -> Bool { isTown[Self.quarter(line[line.count / 2])] }

    /// The routes a way is part of: the short name of a country's great trail, and any.
    private static func route(_ way: VectorTile.Feature) -> (long: String?, any: String?) {
        var any: String?
        for number in 1...6 {
            guard let network = way["route_\(number)_network"] else { continue }
            let (ref, name) = (way["route_\(number)_ref"], way["route_\(number)_name"])
            if ["iwn", "nwn"].contains(network), let text = ref.flatMap({ $0.count <= 6 ? $0 : nil }) ?? name { return (text, text) }
            any = any ?? name ?? ref
        }
        return (nil, any)
    }

    private static func roadName(_ way: VectorTile.Feature, _ kind: String) -> String? {
        let number = way["ref"].map { ref in
            let first = String(ref.prefix { $0 != ";" })
            return switch way["network"] {
            case "us-interstate": "I \(first)"
            case "us-highway": "US \(first)"
            case "us-state": "Hwy \(first)"
            default: first
            }
        }
        let name = name(way).map(short)
        return kind == "motorway" ? number ?? name : name ?? number
    }

    /// The words of an address as on a street sign: the screen is 176 pixels wide.
    static func short(_ name: String) -> String {
        var words = name.split(separator: " ").map(String.init)
        let directions = ["North": "N", "South": "S", "East": "E", "West": "W"]
        if words.count > 2 {
            words[0] = directions[words[0]] ?? words[0]
            words[words.count - 1] = directions[words[words.count - 1]] ?? words[words.count - 1]
        }
        for index in words.indices.dropFirst() { words[index] = signs[words[index]] ?? words[index] }
        return words.joined(separator: " ")
    }

    private static let signs = [
        "Street": "St", "Avenue": "Ave", "Road": "Rd", "Drive": "Dr", "Boulevard": "Blvd", "Lane": "Ln", "Court": "Ct",
        "Place": "Pl", "Circle": "Cir", "Parkway": "Pkwy", "Highway": "Hwy", "Terrace": "Ter", "Freeway": "Fwy",
        "Expressway": "Expy", "Northeast": "NE", "Northwest": "NW", "Southeast": "SE", "Southwest": "SW",
    ]

    // MARK: Water

    private mutating func water(_ areas: [VectorTile.Feature], _ ways: [VectorTile.Feature]) {
        var shores: [[Point]] = [], lakes: [[[Point]]] = []
        for area in areas {
            guard case .lines(let rings) = area.shape, let kind = area["class"], kind != "swimming_pool",
                  area["brunnel"] != "tunnel", area["intermittent"] != "1" else { continue }
            if kind == "ocean" { isAtSea = true }
            if kind != "river" { lakes.append(rings) }
            shores += rings.filter { ring in
                let low = ring.reduce(ring[0], pointwiseMin), high = ring.reduce(ring[0], pointwiseMax)
                return (high - low).max() > 25 * metre
            }
        }
        add(.shore, shores)
        for way in ways {
            guard case .lines(let lines) = way.shape, way["brunnel"] != "tunnel", let kind = way["class"] else { continue }
            // The line of a river goes on through its lakes, where nobody can see it.
            let seen = lines.flatMap { line in line.parts { point in !lakes.contains { $0.surround(point) } } }
            switch kind {
            case "river", "canal": add(.river, seen, name: Self.name(way))
            case "stream": add(.stream, seen)
            default: break
            }
        }
    }

    // MARK: Places

    private mutating func places(_ peaks: [VectorTile.Feature], _ places: [VectorTile.Feature]) {
        for peak in peaks where ["peak", "volcano"].contains(peak["class"]) {
            add(.peak, peak, height: peak.number("ele").flatMap { (-500...9000).contains($0) ? $0 : nil })
        }
        for place in places {
            guard case .places(let points) = place.shape, let point = points.first, Self.isOnTile(point) else { continue }
            let isInTown = isTown[Self.quarter(point)]
            switch (place["class"], place["subclass"]) {
            case ("campsite", _): add(.campsite, place)
            case (_, "viewpoint"): add(.viewpoint, place)
            // Next to a road it is a roof over picnic tables or a bus stop.
            case ("shelter", _), (_, "alpine_hut"), (_, "wilderness_hut"):
                if !roads.isNear(point, further: 60 * metre) { add(.shelter, place) }
            case ("parking", _) where !isInTown: add(.parking, place)
            case (_, "drinking_water") where !isInTown: add(.spring, place)
            default: break
            }
        }
    }

    // MARK: Inside

    private mutating func add(_ kind: Kind, _ lines: [[Point]], name: String? = nil, isOnlyName: Bool = false,
                              isExtra: Bool = false) {
        // Each tile comes with a little of its neighbours. They bring that themselves.
        let own = Rectangle(z: Self.zoom, x: 0, y: 0, width: 1, height: 1)
        let parts = lines.flatMap { cut($0, into: own, edge: Self.edge).first?.pieces ?? [] }
            .map { line in line.map { corner + $0 } }
        guard !parts.isEmpty else { return }
        features.append(Feature(kind: kind, name: name, shape: .lines(parts), isOnlyName: isOnlyName, isExtra: isExtra))
    }

    private mutating func add(_ kind: Kind, _ place: VectorTile.Feature, height: Double? = nil) {
        guard case .places(let points) = place.shape, let point = points.first, Self.isOnTile(point) else { return }
        features.append(Feature(kind: kind, name: Self.name(place), height: height, shape: .place(corner + point)))
    }

    private static func isOnTile(_ point: Point) -> Bool {
        point.x >= 0 && point.y >= 0 && point.x < edge && point.y < edge
    }

    private static func quarter(_ point: Point) -> Int { (point.x < edge / 2 ? 0 : 1) + (point.y < edge / 2 ? 0 : 2) }

    /// As the people there write it, or in letters that every watch has. Nil when nobody wrote it down in those.
    private static func name(_ feature: VectorTile.Feature) -> String? {
        [feature["name"], feature["name:latin"], feature["name_int"]].compactMap(\.self)
            .first { $0.unicodeScalars.allSatisfy { $0.value < 0x250 } }
    }
}

/// Tells whether a place is near one of many lines: their segments, sorted into the squares of a grid over one tile.
struct Neighbours {
    private static let square = 34.0
    /// With a border as wide as what a tile shows of its neighbours, and more.
    private static let count = Int(OpenMap.edge / square) + 6

    private struct Segment {
        var from: Point, to: Point, within: Double

        func distance(to point: Point) -> Double {
            let along = to - from, off = point - from
            let square = along.x * along.x + along.y * along.y
            let share = square > 0 ? min(1, max(0, (off.x * along.x + off.y * along.y) / square)) : 0
            return (off - along * share).length
        }
    }

    private var squares = [[Segment]](repeating: [], count: count * count)
    private(set) var isEmpty = true

    mutating func add(_ line: [Point], within: Double) {
        for (from, to) in zip(line, line.dropFirst()) {
            isEmpty = false
            let low = Self.square(pointwiseMin(from, to) - within), high = Self.square(pointwiseMax(from, to) + within)
            for y in low.y...high.y {
                for x in low.x...high.x { squares[y * Self.count + x].append(Segment(from: from, to: to, within: within)) }
            }
        }
    }

    /// `further`: how much more than was said for each line still counts as near, at most.
    func isNear(_ point: Point, further: Double = 0) -> Bool {
        let low = Self.square(point - further), high = Self.square(point + further)
        for y in low.y...high.y {
            for x in low.x...high.x
            where squares[y * Self.count + x].contains(where: { $0.distance(to: point) <= $0.within + further }) { return true }
        }
        return false
    }

    private static func square(_ point: Point) -> SIMD2<Int> {
        SIMD2<Int>(((point / square).rounded(.down) + 3).clamped(lowerBound: Point(repeating: 0),
                                                                   upperBound: Point(repeating: Double(count - 1))))
    }
}

extension [Point] {
    package var length: Double { zip(self, dropFirst()).reduce(0) { $0 + ($1.1 - $1.0).length } }

    /// What is left of a line without the parts that run along one of the others. It may cross them: being near for less
    /// than `crossing` does not count. What is shorter than `shortest` then goes as well.
    func without(_ others: Neighbours, crossing: Double, shortest: Double) -> [[Point]] {
        var runs: [(isNear: Bool, line: [Point])] = []
        for (from, to) in zip(self, dropFirst()) {
            let steps = Swift.max(1, Int(((to - from).length / 4).rounded(.up)))
            for step in 0..<steps {
                let start = from + (to - from) * (Double(step) / Double(steps))
                let end = step == steps - 1 ? to : from + (to - from) * (Double(step + 1) / Double(steps))
                let isNear = others.isNear((start + end) / 2)
                if runs.last?.isNear == isNear {
                    // Within a segment only its end is worth keeping.
                    if step > 0 { runs[runs.count - 1].line.removeLast() }
                    runs[runs.count - 1].line.append(end)
                } else {
                    runs.append((isNear, [start, end]))
                }
            }
        }
        // A short stretch at a crossing belongs to what comes before or after it, unless there are too many of them.
        var parts: [(line: [Point], near: Double)] = [], goesOn = false
        for run in runs {
            let length = run.line.length
            guard !run.isNear || length < crossing && runs.count > 1 else {
                goesOn = false
                continue
            }
            if goesOn { parts[parts.count - 1].line += run.line.dropFirst() } else { parts.append((run.line, 0)) }
            if run.isNear { parts[parts.count - 1].near += length }
            goesOn = true
        }
        return parts.filter { $0.line.length >= shortest && $0.near < $0.line.length / 2 }.map(\.line)
    }

    /// The parts of a line whose segments have their middle where `isWanted` says yes.
    func parts(_ isWanted: (Point) -> Bool) -> [[Point]] {
        var parts: [[Point]] = [], goesOn = false
        for (from, to) in zip(self, dropFirst()) {
            guard isWanted((from + to) / 2) else {
                goesOn = false
                continue
            }
            if goesOn { parts[parts.count - 1].append(to) } else { parts.append([from, to]) }
            goesOn = true
        }
        return parts
    }
}

private extension [[Point]] {
    /// Whether these rings, holes among them, have the place inside: the number of crossings to its left is odd.
    func surround(_ point: Point) -> Bool {
        var isInside = false
        for ring in self {
            for (from, to) in zip(ring, ring.dropFirst()) where (from.y > point.y) != (to.y > point.y) {
                if point.x < from.x + (to.x - from.x) * (point.y - from.y) / (to.y - from.y) { isInside.toggle() }
            }
        }
        return isInside
    }
}
