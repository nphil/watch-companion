import Foundation
import WatchData

/// A way to follow: a line and the marked places beside it. It belongs to no brand: the app keeps it, a brand makes
/// the file its watch takes from it (and thins the line for that), and whatever else shows a route reads it as it is.
public struct Route: Codable, Equatable, Sendable {
    public struct Point: Codable, Equatable, Sendable {
        /// Degrees.
        public var latitude, longitude: Double
        /// Metres above the sea.
        public var height: Double?

        public init(latitude: Double, longitude: Double, height: Double? = nil) {
            (self.latitude, self.longitude, self.height) = (latitude, longitude, height)
        }

        /// Metres over the ground, on a globe.
        public func distance(to other: Point) -> Double {
            let radians = Double.pi / 180
            let across = (other.latitude - latitude) * radians / 2, along = (other.longitude - longitude) * radians / 2
            let a = sin(across) * sin(across)
                + cos(latitude * radians) * cos(other.latitude * radians) * sin(along) * sin(along)
            return 2 * 6_371_000 * asin(min(1, a.squareRoot()))
        }
    }

    /// A marked place: a hut, water, a turn.
    public struct Waypoint: Codable, Equatable, Sendable {
        public var name: String
        public var latitude, longitude: Double

        public init(name: String, latitude: Double, longitude: Double) {
            (self.name, self.latitude, self.longitude) = (name, latitude, longitude)
        }
    }

    public var name: String
    public var sport: Sport
    /// The whole line, in order.
    public var points: [Point]
    public var waypoints: [Waypoint]

    public init(name: String, sport: Sport = .generic, points: [Point], waypoints: [Waypoint] = []) {
        (self.name, self.sport, self.points, self.waypoints) = (name, sport, points, waypoints)
    }

    /// Metres along the line from its start to each point.
    public func distances() -> [Double] {
        var out: [Double] = []
        out.reserveCapacity(points.count)
        var sum = 0.0
        for i in points.indices {
            if i > 0 { sum += points[i - 1].distance(to: points[i]) }
            out.append(sum)
        }
        return out
    }

    /// Metres climbed, without the jitter of a height sensor. Nil without heights.
    public func ascent() -> Double? {
        var low: Double?, sum = 0.0
        for height in points.lazy.compactMap(\.height) {
            guard let from = low else {
                low = height
                continue
            }
            // Only what is clearly up or down counts: less than this is noise.
            if height > from + 3 {
                sum += height - from
                low = height
            } else if height < from - 3 {
                low = height
            }
        }
        return low == nil ? nil : sum
    }
}

/// A route as the file a watch takes.
public struct RouteFile: Equatable, Sendable {
    public var id: String
    public var bytes: [UInt8]

    public init(id: String, bytes: [UInt8]) {
        (self.id, self.bytes) = (id, bytes)
    }
}

public enum RouteFailure: Error, Equatable, Sendable {
    /// The step of sending at which something went wrong.
    public enum Step: Sendable { case place, start, piece }

    /// The watch said no. `code` is its status; `isOutright` when it turned the message itself down.
    case refused(Step, code: Int, isOutright: Bool)
    /// The watch is there and does not answer.
    case silent(Step)
    /// The link was lost. Worth another try.
    case interrupted
}

public enum RouteEvent: Equatable, Sendable {
    /// The share that arrived, 0 to 1. It never falls.
    case sending(id: String, Double)
    /// The whole file is on the watch.
    case sent(id: String)
    case failed(id: String, RouteFailure)
}
