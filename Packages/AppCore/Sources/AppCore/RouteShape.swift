import Foundation
import Outland
import Trails
import WatchLink

/// A route as its page shows it: its line, its heights, and what one has behind oneself after so many metres.
public struct RouteShape: Sendable {
    /// Thinned for a map.
    public let line: [MapPlace]
    /// Along the line.
    public let metres: Double
    /// Nil for a route without heights.
    public let profile: TrailProfile?
    /// The heights, thinned for a drawing. Empty without any.
    public let hills: [TrailProfile.Height]
    /// How steep each equal part of the way is: metres up or down for every metre along. Empty without heights.
    public let slopes: [Double]

    private let points: [Route.Point]
    private let along: [Double]
    /// Seconds of walking to each of `hills`.
    private let clock: [Double]

    public init(_ route: Route) {
        points = route.points
        along = route.distances()
        metres = along.last ?? 0
        line = points.sampled(most: 700).map { MapPlace(latitude: $0.latitude, longitude: $0.longitude) }
        let heights = zip(points, along).compactMap { point, at in
            point.height.map { TrailProfile.Height(at: at, metres: $0) }
        }
        guard heights.count > 1, metres > 0 else {
            (profile, hills, slopes, clock) = (nil, [], [], [])
            return
        }
        let whole = TrailProfile(heights), thinned = heights.sampled(most: 300)
        let rough = max(TrailProfile(thinned).seconds, 1)
        (profile, hills) = (whole, thinned)
        // Over less than 150 m heights from the air say little.
        slopes = whole.steepness(parts: min(max(Int(metres / 150), 1), 60))
        clock = [0] + (1..<thinned.count).map { last in
            TrailProfile(Array(thinned[...last])).seconds / rough * whole.seconds
        }
    }

    /// Where one is after so many metres.
    public func place(at metres: Double) -> MapPlace? {
        guard let (i, share) = Self.spot(metres, in: along) else { return line.first }
        let (a, b) = (points[i], points[i + 1])
        return MapPlace(latitude: a.latitude + (b.latitude - a.latitude) * share,
                        longitude: a.longitude + (b.longitude - a.longitude) * share)
    }

    /// Metres above the sea after so many metres. Nil without heights.
    public func height(at metres: Double) -> Double? {
        guard let (i, share) = Self.spot(metres, in: hills.map(\.at)) else { return nil }
        return hills[i].metres + (hills[i + 1].metres - hills[i].metres) * share
    }

    /// How steep it is there, over the 150 m around it: metres up for every metre along, less than nothing downhill.
    /// Nil without heights.
    public func slope(at metres: Double) -> Double? {
        let from = max(min(metres, self.metres) - 75, 0), to = min(max(metres, 0) + 75, self.metres)
        guard to > from, let start = height(at: from), let end = height(at: to) else { return nil }
        return (end - start) / (to - from)
    }

    /// Seconds of walking until there, without a rest. Nil without heights.
    public func seconds(to metres: Double) -> Double? {
        guard let (i, share) = Self.spot(metres, in: hills.map(\.at)) else { return nil }
        return clock[i] + (clock[i + 1] - clock[i]) * share
    }

    /// The stretch a place lies on, and how far along it. Nil when there is no stretch.
    private static func spot(_ metres: Double, in along: [Double]) -> (index: Int, share: Double)? {
        guard along.count > 1 else { return nil }
        var low = 0, high = along.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if along[middle] <= metres { low = middle } else { high = middle }
        }
        let length = along[high] - along[low]
        return (low, length > 0 ? min(max((metres - along[low]) / length, 0), 1) : 0)
    }
}
