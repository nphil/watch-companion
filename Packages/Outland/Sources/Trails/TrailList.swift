import Foundation
import Outland

/// Which trails someone wants to see.
public struct TrailFilter: Equatable, Sendable {
    /// Metres, the way people walk it. Nil: any.
    public var length: Range<Double>?
    public var onlyLoops = false
    /// Dirt roads with a name, too.
    public var withTracks = false

    public init() {}

    func takes(_ trail: Trail) -> Bool {
        (trail.kind != .track || withTracks) && (trail.isLoop || !onlyLoops) && length?.contains(trail.usualMetres) != false
    }
}

/// What was found, as a page lists it: the nearest first.
public struct TrailList: Equatable, Sendable {
    public struct Row: Identifiable, Equatable, Sendable {
        public let trail: Trail
        /// Metres from the person to the nearest point of it. Nil when nobody knows where the person is, or that is a
        /// journey away.
        public let away: Double?

        public var id: String { trail.id }
    }

    /// A name on less than half a mile of path is a connection, not a trail.
    static let shortest = 800.0
    /// Farther away than this nobody chooses by it.
    static let journey = 300_000.0

    /// All of them.
    public let rows: [Row]
    /// Whether filtering by it would change anything.
    public let hasLoops: Bool, hasTracks: Bool

    public init() { self.init([], near: nil, person: nil) }

    /// Sorted from the person where that is on the land searched, else from the middle of it.
    public init(_ found: [Trail], near land: TrailRegion?, person: MapPlace?) {
        let from: MapPlace? = person.flatMap { land?.contains($0) == true ? $0 : nil } ?? land?.middle
        let sorted: [(trail: Trail, off: Double)] = found.filter { $0.metres >= Self.shortest }
            .map { ($0, from.map($0.distance) ?? 0) }
            .sorted { ($0.off, $1.trail.metres, $0.trail.id) < ($1.off, $0.trail.metres, $1.trail.id) }
        rows = sorted.map { trail, off in
            guard let person else { return Row(trail: trail, away: nil) }
            let away = from == person ? off : trail.distance(from: person)
            return Row(trail: trail, away: away < Self.journey ? away : nil)
        }
        hasLoops = rows.contains { $0.trail.isLoop } && rows.contains { !$0.trail.isLoop }
        hasTracks = rows.contains { $0.trail.kind == .track }
    }

    public func rows(_ filter: TrailFilter) -> [Row] { rows.filter { filter.takes($0.trail) } }
}

extension Trail {
    /// Metres from a place to the nearest point of the line for a map.
    public func distance(from place: MapPlace) -> Double { line.distance(from: place) }
}

extension [MapPlace] {
    /// Metres from a place to the nearest point of the line. Flat around that place, which is good for a day's drive.
    public func distance(from place: MapPlace) -> Double {
        let up = 111_195.0, across = up * cos(place.latitude * .pi / 180)
        var nearest = Double.infinity, before: SIMD2<Double>?
        for point in self {
            let now = SIMD2((point.longitude - place.longitude) * across, (point.latitude - place.latitude) * up)
            let from = before ?? now, way = now - from, length = (way * way).sum()
            // The part of this stretch that lies nearest: its foot, or one of its ends.
            let share = length > 0 ? Swift.min(Swift.max(-(from * way).sum() / length, 0), 1) : 0
            let off = from + way * share
            nearest = Swift.min(nearest, (off * off).sum())
            before = now
        }
        return nearest.squareRoot()
    }
}

extension TrailRegion {
    public func contains(_ place: MapPlace) -> Bool {
        south <= place.latitude && place.latitude <= north && west <= place.longitude && place.longitude <= east
    }

    /// Metres from south to north and from west to east.
    public var size: (up: Double, across: Double) {
        ((north - south) * 111_195, (east - west) * 111_195 * cos(middle.latitude * .pi / 180))
    }

    /// How much of this land lies in another, 0 to 1.
    public func share(in other: TrailRegion) -> Double {
        let up = min(north, other.north) - max(south, other.south), across = min(east, other.east) - max(west, other.west)
        let whole = (north - south) * (east - west)
        return up > 0 && across > 0 && whole > 0 ? up * across / whole : 0
    }

    /// Around the same middle, each side at least and at most so many metres long.
    public func fit(_ sides: ClosedRange<Double>) -> TrailRegion {
        let up = min(max(size.up, sides.lowerBound), sides.upperBound)
        let across = min(max(size.across, sides.lowerBound), sides.upperBound)
        let tall = TrailRegion(around: middle, metres: up / 2), wide = TrailRegion(around: middle, metres: across / 2)
        return TrailRegion(south: tall.south, west: wide.west, north: tall.north, east: wide.east)
    }

    /// The part in its middle that is as wide as it is long.
    public var square: TrailRegion {
        let side = min(size.up, size.across)
        return fit(side...side)
    }
}
