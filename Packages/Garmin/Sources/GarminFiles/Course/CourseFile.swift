import Foundation
import GarminLink
import WatchData
import WatchLink

/// A FIT course, the file a watch follows a route by. Messages and fields as the FIT SDK's documentation names them.
public enum CourseFile {
    /// At most this many records, and the line never more than this many metres from where it was.
    static let mostPoints = 2000, tolerance = 3.0
    /// A marked place farther from the line than this is not on the route.
    private static let farthestWaypoint = 200.0
    private static let mostWaypoints = 100
    /// What a file calls the marked places, and what the watch shows of one without a name.
    private static let kinds: [(kind: Route.Waypoint.Kind, number: Int, name: String)] = [
        (.summit, 1, "Summit"), (.water, 3, "Water"), (.food, 4, "Food"), (.danger, 5, "Danger"), (.left, 6, "Left"),
        (.right, 7, "Right"), (.straight, 8, "Straight"), (.slightLeft, 19, "Slight left"), (.sharpLeft, 20, "Sharp left"),
        (.slightRight, 21, "Slight right"), (.sharpRight, 22, "Sharp right"), (.turnBack, 23, "Turn back"),
        (.camp, 27, "Camp"), (.shelter, 36, "Shelter"),
    ]
    /// Forks: left, right, middle. Read only.
    private static let forks: [Int: Route.Waypoint.Kind] = [16: .slightLeft, 17: .slightRight, 18: .straight]
    private static let turns: Set<Route.Waypoint.Kind> = [.straight, .slightLeft, .left, .sharpLeft, .slightRight, .right,
                                                          .sharpRight, .turnBack]
    private static let fileType = 6

    private enum Number {
        static let fileIdentity: UInt16 = 0, lap: UInt16 = 19, record: UInt16 = 20, event: UInt16 = 21
        static let course: UInt16 = 31, coursePoint: UInt16 = 32
    }

    /// The file and how many records it holds.
    public static func write(_ route: Route, created: Date) -> (bytes: [UInt8], points: Int) {
        // Distances are of the whole line: thinning cuts corners and would shorten it.
        let distances = route.distances()
        let places = marked(route)
        let kept = Thinning.kept(route.points, keeping: places.map(\.point), tolerance: tolerance, most: mostPoints)
        let start = UInt32(clamping: Int((created.timeIntervalSince1970 - WatchTime.unixEpochOffset).rounded()))
        let times = times(of: kept, distances: distances, sport: route.sport, start: start)
        let end = times.last ?? start
        let climb = route.ascent() ?? 0
        let descent = Route(name: "", points: route.points.map {
            Route.Point(latitude: $0.latitude, longitude: $0.longitude, height: $0.height.map(-))
        }).ascent() ?? 0

        var fit = FitBuilder()
        fit.message(Number.fileIdentity, [.enumeration(0, fileType), .uint16(1, 255), .uint16(2, 0), .uint32z(3, 1),
                                          .uint32(4, Int(start))])
        fit.message(Number.course, [.enumeration(4, route.sport.rawValue),
                                    .name(5, route.name, or: "Route")])
        let first = kept.first.map { route.points[$0] }, last = kept.last.map { route.points[$0] }
        let length = Int(((distances.last ?? 0) * 100).rounded())
        fit.message(Number.lap, [
            .uint32(253, Int(start)), .uint32(2, Int(start)),
            .degrees(3, first?.latitude), .degrees(4, first?.longitude),
            .degrees(5, last?.latitude), .degrees(6, last?.longitude),
            .uint32(7, Int(end - start) * 1000), .uint32(8, Int(end - start) * 1000), .uint32(9, length),
            .uint16(21, Int(climb.rounded())), .uint16(22, Int(descent.rounded())),
        ])
        fit.message(Number.event, event(start, type: 0))
        for (i, index) in kept.enumerated() {
            let point = route.points[index]
            fit.message(Number.record, [
                .uint32(253, Int(times[i])), .degrees(0, point.latitude), .degrees(1, point.longitude),
                .uint32(5, Int((distances[index] * 100).rounded())),
                .uint16(2, point.height.map { Int((($0 + 500) * 5).rounded()) }),
            ])
        }
        for (i, place) in places.enumerated() {
            guard let at = kept.firstIndex(of: place.point) else { continue }
            let point = route.points[place.point], kind = kinds.first { $0.kind == place.waypoint.kind }
            fit.message(Number.coursePoint, [
                .uint16(254, i), .uint32(1, Int(times[at])), .degrees(2, point.latitude), .degrees(3, point.longitude),
                .uint32(4, Int((distances[place.point] * 100).rounded())), .enumeration(5, kind?.number ?? 0),
                .name(6, place.waypoint.name, or: kind?.name ?? "Place"),
            ])
        }
        fit.message(Number.event, event(end, type: 4))  // stop all
        return (fit.file(), kept.count)
    }

    /// The route in a course file. Nil for anything else, and for one that is not whole.
    public static func read(_ bytes: [UInt8]) -> Route? {
        guard let file = try? FitFile(bytes), file.integrity.isIntact,
              file.messages(numbered: Number.fileIdentity).first?.integer(0) == fileType else { return nil }
        func degrees(_ message: FitMessage, _ field: UInt8) -> Double? {
            message.integer(field).map { Double($0) * (180 / 2_147_483_648) }
        }
        var route = Route(name: "", points: [])
        if let course = file.messages(numbered: Number.course).first {
            route.name = course.text(5) ?? ""
            route.sport = course.integer(4).map(Sport.init) ?? .generic
        }
        route.points = file.messages(numbered: Number.record).compactMap { record in
            guard let latitude = degrees(record, 0), let longitude = degrees(record, 1) else { return nil }
            let height = record.number(78, scale: 5, offset: 500) ?? record.number(2, scale: 5, offset: 500)
            return Route.Point(latitude: latitude, longitude: longitude, height: height)
        }
        route.waypoints = file.messages(numbered: Number.coursePoint).compactMap { place in
            guard let latitude = degrees(place, 2), let longitude = degrees(place, 3) else { return nil }
            let number = place.integer(5) ?? 0
            return Route.Waypoint(name: place.text(6) ?? "", latitude: latitude, longitude: longitude,
                                  kind: kinds.first { $0.number == number }?.kind ?? forks[number])
        }
        return route.points.count > 1 ? route : nil
    }

    private static func event(_ time: UInt32, type: Int) -> [FitBuilder.Value] {
        [.uint32(253, Int(time)), .enumeration(0, 0), .enumeration(1, type), .uint8(4, 0)]
    }

    /// The marked places that lie on the line, each with the point of the line next to it, in their order.
    private static func marked(_ route: Route) -> [(point: Int, waypoint: Route.Waypoint)] {
        var reached = 0
        return route.waypoints.prefix(mostWaypoints).compactMap { waypoint -> (point: Int, waypoint: Route.Waypoint)? in
            let place = Route.Point(latitude: waypoint.latitude, longitude: waypoint.longitude)
            func off(_ point: Int) -> Double { place.distance(to: route.points[point]) }
            var nearest = (point: 0, metres: Double.infinity)
            for point in route.points.indices {
                let metres = off(point)
                if metres < nearest.metres { nearest = (point, metres) }
            }
            guard nearest.metres <= farthestWaypoint else { return nil }
            guard let kind = waypoint.kind, turns.contains(kind) else { return (nearest.point, waypoint) }
            // A file has its turns in the order of the way: where that passes twice, the pass after the last turn counts.
            let pass = route.points.indices[reached...].first { off($0) <= nearest.metres + 20 }
            guard var at = pass else { return (nearest.point, waypoint) }
            while at + 1 < route.points.count, off(at + 1) < off(at) { at += 1 }
            reached = at
            return (at, waypoint)
        }
        .sorted { $0.point < $1.point }
    }

    /// A course says when its points are passed: at an easy pace for the sport, and always later than the one before.
    private static func times(of kept: [Int], distances: [Double], sport: Sport, start: UInt32) -> [UInt32] {
        let speed = sport.easySpeed
        var last = start &- 1
        return kept.map { index in
            last = max(last &+ 1, start &+ UInt32(distances[index] / speed))
            return last
        }
    }
}
