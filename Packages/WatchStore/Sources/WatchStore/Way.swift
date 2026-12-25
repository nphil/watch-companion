import Foundation
import WatchData

/// A recording's line for a map: few points, and nowhere the watch cannot have been.
struct Way {
    /// Where the watch was, in metres from the first place, and when.
    private struct Place {
        var x: Double, y: Double, time: Double
        var index: Int
    }

    private static let most = 300
    private static let metresPerDegree = 111_195.0
    /// How far a place may be off without having been a jump.
    private static let slack = 20.0

    /// Empty when the recording has hardly any places.
    static func line(of track: Track, sport: String) -> [ActivityWay.Position] {
        var places: [Place] = []
        var origin: (latitude: Double, longitude: Double, narrowing: Double)?
        for index in 0..<track.count {
            guard let latitude = track.latitude(at: index), let longitude = track.longitude(at: index) else { continue }
            let from = origin ?? (latitude, longitude, cos(latitude * .pi / 180))
            origin = from
            // The short way round, also across the date line.
            let east = (longitude - from.longitude).remainder(dividingBy: 360)
            places.append(Place(x: east * from.narrowing * metresPerDegree, y: (latitude - from.latitude) * metresPerDegree,
                                time: track.time(at: index).timeIntervalSince1970, index: index))
        }
        guard places.count > 10 else { return [] }
        return thinned(plausible(places, metresPerSecond: topSpeed(of: sport))).compactMap { place in
            guard let latitude = track.latitude(at: place.index), let longitude = track.longitude(at: place.index) else { return nil }
            return ActivityWay.Position(latitude: latitude, longitude: longitude)
        }
    }

    /// Generous: this finds wrong places, not fast people. Anything unknown may be a flight.
    private static func topSpeed(of sport: String) -> Double {
        switch sport {
        case "running", "walking", "hiking", "mountaineering", "swimming": 12
        case "cycling": 35
        default: 300
        }
    }

    /// Without the places that could only be reached by a jump. The recording is cut at each jump; the longest piece is
    /// right, and a short one next to it is right if it could be reached from there in the time.
    private static func plausible(_ places: [Place], metresPerSecond: Double) -> [Place] {
        func isJump(_ a: Place, _ b: Place) -> Bool {
            hypot(a.x - b.x, a.y - b.y) > abs(b.time - a.time) * metresPerSecond + slack
        }
        var pieces: [Range<Int>] = []
        var start = 0
        for index in 1...places.count where index == places.count || isJump(places[index - 1], places[index]) {
            pieces.append(start..<index)
            start = index
        }
        guard pieces.count > 1, let longest = pieces.indices.max(by: { pieces[$0].count < pieces[$1].count }) else { return places }
        /// A long piece is no mistake of the receiver, however it was reached.
        func isLong(_ piece: Range<Int>) -> Bool { piece.count * 10 >= places.count }
        var kept = [pieces[longest]]
        for piece in pieces[..<longest].reversed() where isLong(piece) || !isJump(places[piece.upperBound - 1], places[kept[0].lowerBound]) {
            kept.insert(piece, at: 0)
        }
        for piece in pieces[(longest + 1)...]
        where isLong(piece) || !isJump(places[kept[kept.count - 1].upperBound - 1], places[piece.lowerBound]) {
            kept.append(piece)
        }
        return kept.flatMap { places[$0] }
    }

    /// Douglas and Peucker's way, the worst place first: a point is added where the line is furthest off, until it is
    /// nowhere off by more than can be seen on a map of the whole, or there are enough points.
    private static func thinned(_ places: [Place]) -> [Place] {
        struct Leg { var first: Int, last: Int, worst: Int, off: Double }
        func leg(_ first: Int, _ last: Int) -> Leg {
            let a = places[first], b = places[last]
            let (dx, dy) = (b.x - a.x, b.y - a.y), length = dx * dx + dy * dy
            var worst = first, most = 0.0
            for index in first..<last {
                let (x, y) = (places[index].x - a.x, places[index].y - a.y)
                let along = length > 0 ? min(max((x * dx + y * dy) / length, 0), 1) : 0
                let (ox, oy) = (x - along * dx, y - along * dy), off = ox * ox + oy * oy
                if off > most { (worst, most) = (index, off) }
            }
            return Leg(first: first, last: last, worst: worst, off: most)
        }
        var (low, high) = (places[0], places[0])
        for place in places {
            (low.x, low.y) = (min(low.x, place.x), min(low.y, place.y))
            (high.x, high.y) = (max(high.x, place.x), max(high.y, place.y))
        }
        let allowed = min(max(max(high.x - low.x, high.y - low.y) / 400, 2), 8)
        var legs = [leg(0, places.count - 1)]
        while legs.count < most - 1, let worst = legs.indices.max(by: { legs[$0].off < legs[$1].off }),
              legs[worst].off > allowed * allowed {
            let old = legs[worst]
            legs[worst] = leg(old.first, old.worst)
            legs.append(leg(old.worst, old.last))
        }
        return legs.sorted { $0.first < $1.first }.map { places[$0.first] } + [places[places.count - 1]]
    }
}
