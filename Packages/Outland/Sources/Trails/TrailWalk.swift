import Foundation
import WatchLink

/// Which way someone walks a trail.
public struct TrailWalk: Hashable, Sendable {
    /// From its end to its start.
    public var isReversed = false
    /// To the other end and back again. Says nothing about a loop.
    public var isBothWays = false

    public init(isReversed: Bool = false, isBothWays: Bool = false) {
        (self.isReversed, self.isBothWays) = (isReversed, isBothWays)
    }

    /// Tells a trail walked this way from the same one walked another way.
    public func key(_ trail: Trail) -> String {
        trail.id + (isReversed ? "|reversed" : "") + (isBothWays ? "|both" : "")
    }

    public func route(_ route: Route) -> Route {
        var walked = route
        if isReversed { walked.points.reverse() }
        if isBothWays { walked.points += walked.points.reversed().dropFirst() }
        // Its turns were for the other direction.
        if self != TrailWalk() { walked.waypoints.removeAll { $0.kind?.isTurn == true } }
        return walked
    }

    public func profile(_ profile: TrailProfile) -> TrailProfile {
        let walked = isReversed ? profile.reversed() : profile
        return isBothWays ? walked.thereAndBack() : walked
    }
}

extension Trail {
    /// Farther than this one way nobody walks there and back in a day.
    private static let halfADay = 16_000.0

    /// How people walk it: a trail that is no loop to its end and back to the car, as every guide counts it. One way
    /// alone, a trail down from a ridge road would seem to have no climb at all.
    public var isUsuallyBothWays: Bool { !isLoop && !isOpenEnded && metres <= Self.halfADay }

    /// How far one walks then.
    public var usualMetres: Double { isUsuallyBothWays ? 2 * metres : metres }

    /// From the lower end, where one can begin at both. `profile` goes from its start to its end; without one it begins
    /// at its start.
    public func usualWalk(_ profile: TrailProfile?) -> TrailWalk {
        var walk = TrailWalk(isBothWays: isUsuallyBothWays)
        if canStartAtEnd, let start = profile?.heights.first, let end = profile?.heights.last {
            // A few metres do not make one of them the lower one.
            walk.isReversed = start.metres > end.metres + 15
        }
        return walk
    }
}

extension Route.Waypoint.Kind {
    var isTurn: Bool {
        switch self {
        case .straight, .slightLeft, .left, .sharpLeft, .slightRight, .right, .sharpRight, .turnBack: true
        case .summit, .water, .food, .shelter, .camp, .danger: false
        }
    }
}

extension TrailProfile {
    /// How steep it is in each of so many equal parts of the way: metres up or down for every metre along.
    public func steepness(parts: Int) -> [Double] {
        guard parts > 0, metres > 0, heights.count > 1 else { return [] }
        let step = metres / Double(parts)
        var next = 1
        let edges: [Double] = (0...parts).map { part in
            let at = Double(part) * step
            while next < heights.count - 1, heights[next].at < at { next += 1 }
            let (a, b) = (heights[next - 1], heights[next])
            return b.at > a.at ? a.metres + (b.metres - a.metres) * min(max((at - a.at) / (b.at - a.at), 0), 1) : b.metres
        }
        return zip(edges, edges.dropFirst()).map { abs($1 - $0) / step }
    }
}
