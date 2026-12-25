import Foundation
import Outland
import ScreenData
import Trails
import WatchLink

/// Made-up trails, for looking around and for pictures: the same ones wherever someone looks.
struct SampleTrails: TrailSource, WaySource, LoopSource {
    /// Where the made-up iPhone is: at the made-up hike.
    static let place = MapPlace(latitude: 38.575, longitude: -78.31)

    private struct Plan {
        var name: String
        /// Metres east and north of the middle, and the way the trail sets off in degrees from north.
        var east, north, course: Double
        var metres: Double
        var isLoop = false
        var kind = Trail.Kind.path
    }

    private static let plans: [Plan] = [
        Plan(name: "Walnut Creek Loop", east: 900, north: -700, course: 40, metres: 8400, isLoop: true),
        Plan(name: "Ridge Trail", east: -5200, north: -4600, course: 35, metres: 14_800),
        Plan(name: "Juniper Canyon Trail", east: 2400, north: 1500, course: 80, metres: 6100),
        Plan(name: "Lookout Trail", east: -1800, north: 900, course: 320, metres: 3300),
        Plan(name: "Old Mill Path", east: -600, north: -2600, course: 200, metres: 2100),
        Plan(name: "Granite Pass Trail", east: 4300, north: -3900, course: 120, metres: 10_900),
        Plan(name: "Cedar Falls Trail", east: 3600, north: 5200, course: 10, metres: 4700),
        Plan(name: "Meadow Loop", east: -4100, north: 4200, course: 250, metres: 3900, isLoop: true),
        Plan(name: "Fern Hollow Trail", east: -7300, north: 1500, course: 170, metres: 5600),
        Plan(name: "Long Ridge National Trail", east: -9500, north: 9800, course: 128, metres: 27_400, kind: .signed),
        Plan(name: "Lakeside Path", east: 7600, north: 1900, course: 340, metres: 2800),
        Plan(name: "Pine Knob Road", east: 5200, north: -7600, course: 280, metres: 7200, kind: .track),
        Plan(name: "Upper Valley Road", east: -3300, north: -8200, course: 60, metres: 9100, kind: .track),
    ]

    func trails(in region: TrailRegion) -> AsyncThrowingStream<TrailSearch, any Error> {
        AsyncThrowingStream { continuation in
            let work = Task {
                if Show.asked.page == "trailsoff" { return continuation.finish(throwing: AreaError.unreachable) }
                let all = Show.asked.page == "trailsnone" ? [] : Self.plans.enumerated().map { Self.trail($1, seed: $0, in: region) }
                let isSlow = Show.asked.page == nil
                for count in stride(from: 0, to: all.count, by: 3) where isSlow {
                    try await Task.sleep(for: .milliseconds(220))
                    continuation.yield(TrailSearch(share: Double(count) / Double(all.count), trails: Array(all[..<count]), isDone: false))
                }
                if Show.asked.page == "trailsearching" {
                    continuation.yield(TrailSearch(share: 0.45, trails: Array(all.prefix(6)), isDone: false))
                    return try await Task.sleep(for: .seconds(3600))
                }
                continuation.yield(TrailSearch(share: 1, trails: all, isDone: true))
                continuation.finish()
            }
            continuation.onTermination = { _ in work.cancel() }
        }
    }

    func profile(of trail: Trail) async throws -> TrailProfile {
        let route = try await route(of: trail)
        return TrailProfile(zip(route.distances(), route.points).map { .init(at: $0, metres: $1.height ?? 0) })
    }

    func route(of trail: Trail) async throws -> Route {
        // Its own line is thinned: a point every 40 m on it again.
        let rough = Route(name: trail.name, sport: .hiking,
                          points: trail.line.map { Route.Point(latitude: $0.latitude, longitude: $0.longitude) })
        let along = rough.distances(), length = along.last ?? 0, count = max(Int(length / 40), 2)
        var next = 1
        let points = (0...count).map { i in
            let at = length * Double(i) / Double(count)
            while next < along.count - 1, along[next] < at { next += 1 }
            let (a, b) = (rough.points[next - 1], rough.points[next])
            let share = (at - along[next - 1]) / max(along[next] - along[next - 1], 0.001)
            let latitude = a.latitude + (b.latitude - a.latitude) * share
            let longitude = a.longitude + (b.longitude - a.longitude) * share
            return Route.Point(latitude: latitude, longitude: longitude, height: Self.height(latitude, longitude))
        }
        return Route(name: trail.name, sport: .hiking, points: points)
    }

    private static let rounds: [(names: [String], plan: Plan)] = [
        (["Lookout Trail", "Old Mill Path"], Plan(name: "", east: -1500, north: -900, course: 300, metres: 6800, isLoop: true)),
        (["Juniper Canyon Trail", "Ridge Trail"], Plan(name: "", east: 2100, north: 1300, course: 20, metres: 9700, isLoop: true)),
        (["Fern Hollow Trail", "Meadow Loop"], Plan(name: "", east: -5600, north: 2100, course: 150, metres: 12_600, isLoop: true)),
    ]

    func loops(near place: MapPlace, metres: ClosedRange<Double>) -> AsyncThrowingStream<[Loop], any Error> {
        AsyncThrowingStream { continuation in
            let land = TrailRegion(around: Self.place)
            let all = Self.rounds.enumerated().map { i, round in
                Loop(id: "sample-\(i)", line: Self.trail(round.plan, seed: i + 20, in: land).line, trails: round.names)
            }
            continuation.yield(all.filter { metres.contains($0.metres) })
            continuation.finish()
        }
    }

    /// The newest activities, as if they had gone along some of these trails: two of them whole, one in part.
    static func walks(like walks: [WaysPage.Walk]) -> [WaysPage.Walk] {
        zip(walks, [(3, 1.0), (4, 1.0), (1, 0.5)]).map { walk, went in
            let line = around[went.0].line
            return WaysPage.Walk(row: walk.row, line: line.prefix(Int(Double(line.count) * went.1)).map {
                Place(latitude: $0.latitude, longitude: $0.longitude)
            })
        }
    }

    // MARK: Drawing

    private static let around = plans.enumerated().map { trail($1, seed: $0, in: TrailRegion(around: place)) }

    /// For the pictures: along the first trail, and a bit beside it.
    static var touches: [MapPlace] {
        // The summit everybody climbs there, from the end of the road.
        if Show.asked.hasRealMap {
            return [MapPlace(latitude: 38.57042, longitude: -78.30035), MapPlace(latitude: 38.55163, longitude: -78.31456)]
        }
        let line = around[0].line
        let last = line[line.count * 6 / 10]
        return [line[line.count / 20], line[line.count * 3 / 10], last,
                MapPlace(latitude: last.latitude - 0.012, longitude: last.longitude + 0.009)]
    }

    func nearestWay(to place: MapPlace, within metres: Double) async throws -> MapPlace? {
        let all = Self.around.flatMap(\.line).map { (place: $0, off: [$0].distance(from: place)) }
        return all.min { $0.off < $1.off }.flatMap { $0.off <= metres ? $0.place : nil }
    }

    /// Along the trail that both lie on, else straight over the land.
    func way(from start: MapPlace, to end: MapPlace, avoiding walked: [[MapPlace]]) async throws -> Leg {
        if Show.asked.page == nil { try await Task.sleep(for: .milliseconds(250)) }
        for trail in Self.around {
            let line = trail.line
            guard let from = line.firstIndex(of: start), let to = line.firstIndex(of: end), from != to else { continue }
            let along = Array(line[min(from, to)...max(from, to)]), there = from < to ? along : along.reversed()
            guard trail.isLoop else { return Leg(line: there) }
            // On a ring there are two ways.
            let round = Array(line[max(from, to)...] + line[...min(from, to)]), other = from < to ? round.reversed() : round
            let (one, two) = (Leg(line: there), Leg(line: other))
            let isWalked = walked.contains { $0.contains(there[there.count / 2]) }
            return isWalked || (walked.isEmpty && two.metres < one.metres) ? two : one
        }
        return Leg(line: [start, end], straight: [[start, end]])
    }

    func route(along line: [MapPlace], name: String) async throws -> Route {
        try await route(of: Trail(id: "drawn", name: name, way: line))
    }

    // MARK: Making them up

    /// A line that wanders the way paths do, and comes back when it is a loop.
    private static func trail(_ plan: Plan, seed: Int, in region: TrailRegion) -> Trail {
        let s = Double(seed) * 1.7, steps = 160, step = plan.metres / Double(steps)
        var (x, y) = (plan.east, plan.north)
        var places: [(x: Double, y: Double)] = [(x, y)]
        for i in 0..<steps {
            let share = Double(i) / Double(steps)
            let wander = 34 * sin(share * 9 + s) + 26 * sin(share * 23 + 2 * s) + 20 * sin(share * 47 + 3 * s)
            let course = (plan.course + (plan.isLoop ? share * 360 : 0) + wander) * .pi / 180
            x += sin(course) * step
            y += cos(course) * step
            places.append((x, y))
        }
        // What a loop misses its start by is spread over all of it.
        let miss = plan.isLoop ? (x: places[steps].x - places[0].x, y: places[steps].y - places[0].y) : (x: 0, y: 0)
        let middle = region.middle, up = 111_195.0, across = up * cos(middle.latitude * .pi / 180)
        let way = places.enumerated().map { i, place in
            let share = Double(i) / Double(steps)
            return MapPlace(latitude: middle.latitude + (place.y - miss.y * share) / up,
                            longitude: middle.longitude + (place.x - miss.x * share) / across)
        }
        return Trail(id: "sample-\(seed)", name: plan.name, kind: plan.kind, way: way, isLoop: plan.isLoop,
                     isOpenEnded: plan.kind == .signed)
    }

    /// Rolling hills, the same everywhere on earth.
    private static func height(_ latitude: Double, _ longitude: Double) -> Double {
        let x = longitude * 780, y = latitude * 1112  // about 100 m each
        return 640 + 150 * sin(x / 21 + 1) * cos(y / 17) + 70 * sin(x / 9 + y / 11) + 18 * sin(x / 3.1 - y / 4.3)
    }
}
