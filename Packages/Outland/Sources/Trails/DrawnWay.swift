import Foundation
import Outland

/// A way that somebody draws: the places they touched on a map, and how one gets from each of them to the next.
public struct DrawnWay: Equatable, Sendable {
    /// Where it begins. Nil: nothing was touched yet.
    public private(set) var start: MapPlace?
    /// From touch to touch: each begins where the one before ends.
    public private(set) var legs: [Leg] = []

    public init() {}

    public var end: MapPlace? { legs.last?.line.last ?? start }
    /// The places touched, in order.
    public var places: [MapPlace] { [start].compactMap(\.self) + legs.compactMap(\.line.last) }
    public var metres: Double { legs.reduce(0) { $0 + $1.metres } }
    /// All of it as one line. Empty before the first touch, a single place after it.
    public var line: [MapPlace] {
        legs.reduce(into: [start].compactMap(\.self)) { $0 += $1.line.dropFirst() }
    }
    /// The parts of it that follow no way on the map.
    public var straight: [[MapPlace]] { legs.flatMap(\.straight) }
    /// Metres of it on ways that are private or closed, says the map.
    public var closed: Double { legs.reduce(0) { $0 + $1.closed } }
    /// It ends where it began.
    public var isClosed: Bool { !legs.isEmpty && end == start }
    /// It ends where it began, and the second half is the first one walked back.
    public var isThereAndBack: Bool {
        let line = line
        return line.count > 2 && line.elementsEqual(line.reversed())
    }

    public mutating func begin(at place: MapPlace) { (start, legs) = (place, []) }

    /// The way to the next place. It counts as beginning at the end and as ending at that place, to the point, or a
    /// loop would miss its start by a centimetre and never close.
    public mutating func add(_ leg: Leg, to place: MapPlace) {
        guard let end else { return }
        var line = leg.line
        (line[0], line[line.count - 1]) = (end, place)
        legs.append(Leg(line: line, straight: leg.straight, closed: leg.closed, repeated: leg.repeated))
    }

    /// Takes the last touch back.
    public mutating func undo() {
        if legs.popLast() == nil { start = nil }
    }

    /// The same way back to where it began.
    public mutating func turnBack() {
        guard !legs.isEmpty else { return }
        legs.append(Leg(line: line, straight: straight, closed: closed, repeated: metres).reversed)
    }

    /// From its end to its start.
    public mutating func reverse() {
        start = end
        legs = legs.reversed().map(\.reversed)
    }
}

extension Leg {
    fileprivate var reversed: Leg {
        Leg(line: line.reversed(), straight: straight.reversed().map { $0.reversed() }, closed: closed, repeated: repeated)
    }
}

extension [Trail] {
    /// What someone on foot would call a way: the trail it follows, or the two it is made of, in the order they are
    /// walked. Nil for one that mostly follows no trail with a name.
    public func name(along line: [MapPlace]) -> String? {
        let along = line.distances()
        guard let length = along.last, length > 0 else { return nil }
        let step: Double = Swift.max(length / 300, Swift.min(100, length / 10))
        let land = TrailRegion(around: line)
        let near: [(trail: Trail, box: TrailRegion)] = map { ($0, $0.box.grown(by: Self.reach)) }.filter { $0.box.touches(land) }
        var names: [(name: String, metres: Double)] = []
        var next = 1
        for at in stride(from: step / 2, to: length, by: step) {
            while next < along.count - 1, along[next] < at { next += 1 }
            let (a, b) = (line[next - 1], line[next])
            let stretch: Double = Swift.max(along[next] - along[next - 1], 1e-9)
            let share: Double = Swift.min(Swift.max((at - along[next - 1]) / stretch, 0), 1)
            let place = MapPlace(latitude: a.latitude + (b.latitude - a.latitude) * share,
                                 longitude: a.longitude + (b.longitude - a.longitude) * share)
            guard let trail = Self.trail(at: place, among: near) else { continue }
            if let known = names.firstIndex(where: { $0.name == trail.name }) {
                names[known].metres += step
            } else {
                names.append((trail.name, step))
            }
        }
        let most = names.sorted { $0.metres > $1.metres }
        guard let first = most.first, first.metres >= length / 3 else { return nil }
        guard most.count > 1, most[1].metres >= length / 4 else { return first.name }
        return names.map(\.name).filter { $0 == first.name || $0 == most[1].name }.asOneName
    }

    /// Metres: so far beside a trail one still walks on it.
    private static var reach: Double { 30 }

    /// The nearest. Where a long signed route runs over a trail with a name of its own, the trail is what people know.
    private static func trail(at place: MapPlace, among near: [(trail: Trail, box: TrailRegion)]) -> Trail? {
        var best: (trail: Trail, off: Double)?
        for (trail, box) in near where box.contains(place) {
            let off: Double = trail.way.distance(from: place) + (trail.kind == .signed ? 5 : 0)
            if off <= reach, off < best?.off ?? .infinity { best = (trail, off) }
        }
        return best?.trail
    }
}

extension [String] {
    /// What people call a way over these trails: "Cedar Run and High Ridge" after the first two of them, and one alone by
    /// its whole name. Nil without any.
    var asOneName: String? {
        count > 1 ? prefix(2).map(\.withoutTrail).joined(separator: " and ") : first
    }
}

extension Loop {
    /// Round trips are looked at, saved and sent like any trail. One over trails without a name has none either.
    public func trail(called fallback: String) -> Trail {
        Trail(id: "round|\(id)", name: trails.asOneName ?? fallback, way: line, isLoop: true)
    }
}

extension String {
    /// "Cedar Run" for "Cedar Run Trail".
    fileprivate var withoutTrail: String {
        for ending in [" Trail", " Path"] where hasSuffix(ending) && count > ending.count { return String(dropLast(ending.count)) }
        return self
    }
}

extension TrailRegion {
    fileprivate func grown(by metres: Double) -> TrailRegion {
        let up = metres / 111_195, across = up / max(cos(middle.latitude * .pi / 180), 0.05)
        return TrailRegion(south: south - up, west: west - across, north: north + up, east: east + across)
    }

    fileprivate func touches(_ other: TrailRegion) -> Bool {
        south <= other.north && other.south <= north && west <= other.east && other.west <= east
    }
}
