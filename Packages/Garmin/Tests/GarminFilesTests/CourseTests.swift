import Foundation
import GarminLink
import Testing
import WatchData
import WatchLink
@testable import GarminFiles

struct CourseTests {
    /// A made-up winding way near the middle of nowhere: `count` points about 3 m apart, climbing and falling.
    static func line(_ count: Int) -> [Route.Point] {
        (0..<count).map { i in
            let t = Double(i)
            return Route.Point(latitude: 0.5 + t * 0.000_025 + 0.000_4 * sin(t / 37),
                               longitude: 0.5 + 0.002 * sin(t / 211),
                               height: 300 + 80 * sin(t / 900))
        }
    }

    private static func route(_ count: Int, waypoints: [Route.Waypoint] = []) -> Route {
        Route(name: "Ridge way", sport: .hiking, points: line(count), waypoints: waypoints)
    }

    private static let created = Date(timeIntervalSince1970: 1_780_000_000)

    @Test func comesBackAsItWas() throws {
        let points = Self.line(300)
        let hut = Route.Waypoint(name: "Hut", latitude: points[120].latitude, longitude: points[120].longitude)
        let elsewhere = Route.Waypoint(name: "Far", latitude: 1, longitude: 1)
        let made = CourseFile.write(Self.route(300, waypoints: [elsewhere, hut]), created: Self.created)
        let read = try #require(CourseFile.read(made.bytes))
        #expect(read.name == "Ridge way" && read.sport == .hiking && read.points.count == made.points)
        #expect(read.waypoints.map(\.name) == ["Hut"])
        for (a, b) in [(read.points.first, points.first), (read.points.last, points.last)] {
            let a = try #require(a), b = try #require(b)
            #expect(a.distance(to: b) < 0.1 && abs(a.height! - b.height!) < 0.2)
        }
    }

    /// Turns and marked places keep what they are. Those without a name say it.
    @Test func keepsWhatAPlaceIs() throws {
        let points = Self.line(1500)
        let places = Route.Waypoint.Kind.allCases.enumerated().map { i, kind in
            Route.Waypoint(name: i % 2 == 0 ? "" : "Named \(i)", latitude: points[(i + 1) * 100].latitude,
                           longitude: points[(i + 1) * 100].longitude, kind: kind)
        }
        let made = CourseFile.write(Self.route(1500, waypoints: places), created: Self.created)
        let read = try #require(CourseFile.read(made.bytes))
        #expect(read.waypoints.map(\.kind) == Route.Waypoint.Kind.allCases)
        #expect(read.waypoints[0].name == "Straight" && read.waypoints[1].name == "Named 1")
        let numbers = try FitFile(made.bytes).messages(numbered: 32).compactMap { $0.integer(5) }
        #expect(numbers == [8, 19, 6, 20, 21, 7, 22, 23, 1, 3, 4, 36, 27, 5])
    }

    /// Out and back on the same path: a turn of the way back belongs to the way back.
    @Test func putsATurnOnTheRightPass() throws {
        let out = Self.line(400), points = out + out.reversed()
        func turn(_ kind: Route.Waypoint.Kind, _ at: Int) -> Route.Waypoint {
            Route.Waypoint(name: "", latitude: out[at].latitude, longitude: out[at].longitude, kind: kind)
        }
        let route = Route(name: "Out and back", points: points,
                          waypoints: [turn(.left, 100), turn(.turnBack, 399), turn(.right, 100)])
        let file = try FitFile(CourseFile.write(route, created: Self.created).bytes)
        let metres = file.messages(numbered: 32).compactMap { $0.number(4, scale: 100) }
        let along = route.distances()
        #expect(zip(metres, [100, 399, 699]).allSatisfy { abs($0 - along[$1]) < 4 } && metres.count == 3)
    }

    /// The order and the fields that the FIT SDK's documentation asks of a course.
    @Test func followsTheRulesForACourse() throws {
        let route = Self.route(500)
        let bytes = CourseFile.write(route, created: Self.created).bytes
        let file = try FitFile(bytes)
        #expect(file.integrity.isIntact)
        #expect(bytes[0] == 14 && Checksum.of(Array(bytes[0..<12])) == UInt16(bytes[12]) | UInt16(bytes[13]) << 8)
        let numbers = file.messages.map(\.number)
        let records = numbers.filter { $0 == 20 }.count
        #expect(numbers == [0, 31, 19, 21] + Array(repeating: 20, count: records) + [21])
        let identity = try #require(file.messages(numbered: 0).first)
        #expect(identity.integer(0) == 6 && identity.integer(4) != nil)
        let course = try #require(file.messages(numbered: 31).first)
        #expect(course.text(5) == "Ridge way" && course.integer(4) == Sport.hiking.rawValue)
        let events = file.messages(numbered: 21)
        #expect(events.map { $0.integer(0) } == [0, 0] && events.map { $0.integer(1) } == [0, 4])
        let lap = try #require(file.messages(numbered: 19).first)
        let length = try #require(route.distances().last)
        #expect(abs(lap.number(9, scale: 100)! - length) < 1)
        #expect(lap.integer(3) != nil && lap.integer(5) != nil && lap.date(2) != nil)
        let record = file.messages(numbered: 20)
        let times = record.compactMap { $0.integer(253) }, far = record.compactMap { $0.number(5, scale: 100) }
        #expect(times.count == records && zip(times, times.dropFirst()).allSatisfy { $0 < $1 })
        #expect(far.first == 0 && far == far.sorted() && abs(far.last! - length) < 1)
    }

    @Test(arguments: [3_000, 100_000])
    func thinsALongLineWithoutMovingIt(count: Int) {
        let points = Self.line(count)
        let kept = Thinning.kept(points, keeping: [count / 3], tolerance: CourseFile.tolerance,
                                 most: CourseFile.mostPoints)
        #expect(kept.first == 0 && kept.last == count - 1 && kept.contains(count / 3))
        #expect(kept.count <= CourseFile.mostPoints && kept.count < count / 3)
        #expect(Self.farthest(points, from: kept) <= CourseFile.tolerance + 0.1)
    }

    @Test func holdsToTheMostPoints() {
        var dice = SystemRandomNumberGenerator()
        let points = (0..<6_000).map { i in
            Route.Point(latitude: 0.5 + Double(i) * 0.000_1, longitude: 0.5 + .random(in: 0..<0.000_4, using: &dice))
        }
        let kept = Thinning.kept(points, keeping: [], tolerance: 3, most: 2_000)
        #expect(kept.count <= 2_000 && kept.count > 1_500 && kept.first == 0 && kept.last == 5_999)
    }

    /// The most metres any point is from the line through the kept ones, over the ground.
    private static func farthest(_ points: [Route.Point], from kept: [Int]) -> Double {
        var worst = 0.0
        let metres = 111_195.0
        for (a, b) in zip(kept, kept.dropFirst()) {
            let dx = (points[b].longitude - points[a].longitude) * metres
            let dy = (points[b].latitude - points[a].latitude) * metres
            for i in a...b {
                let px = (points[i].longitude - points[a].longitude) * metres
                let py = (points[i].latitude - points[a].latitude) * metres
                let along = max(0, min(1, (px * dx + py * dy) / max(dx * dx + dy * dy, 1e-9)))
                worst = max(worst, hypot(px - along * dx, py - along * dy))
            }
        }
        return worst
    }

    @Test func writesOnlyTextTheWatchCanShow() {
        #expect(FitBuilder.shown("Fjällweg – 2 🥾 Łódź") == "Fjällweg - 2 Lódz")
        #expect(FitBuilder.shown("🥾🥾") == "")
        #expect(FitBuilder.shown(String(repeating: "ä", count: 40)).utf8.count <= 31)
    }

    @Test func readsOnlyCourses() {
        #expect(CourseFile.read([]) == nil && CourseFile.read(Array("<gpx/>".utf8)) == nil)
        let good = CourseFile.write(Self.route(50), created: Self.created).bytes
        #expect(CourseFile.read(Array(good.dropLast(20))) == nil)
        var activity = FitWriter()
        activity.message(0, [.code(0, 4)])
        #expect(CourseFile.read(activity.file()) == nil)
    }
}
