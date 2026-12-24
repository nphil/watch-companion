import AppSources
import Foundation
import Testing
import WatchLink
@testable import Outland

/// Metres east and north of a made-up place, where there is nothing.
private enum Ground {
    static let latitude = 20.0, longitude = 10.0
    static let degree = 40_075_016.7 / 360

    static func point(_ east: Double, _ north: Double, height: Double? = nil) -> Route.Point {
        Route.Point(latitude: latitude + north / degree,
                    longitude: longitude + east / degree / cos(latitude * .pi / 180), height: height)
    }

    /// A line through these places, with a point every 10 m.
    static func line(_ corners: [(Double, Double)]) -> [Route.Point] {
        var points = [point(corners[0].0, corners[0].1)]
        for (from, to) in zip(corners, corners.dropFirst()) {
            let length = ((to.0 - from.0) * (to.0 - from.0) + (to.1 - from.1) * (to.1 - from.1)).squareRoot()
            let steps = max(1, Int(length / 10))
            for step in 1...steps {
                let share = Double(step) / Double(steps)
                points.append(point(from.0 + (to.0 - from.0) * share, from.1 + (to.1 - from.1) * share))
            }
        }
        return points
    }

    static func route(_ corners: [(Double, Double)], name: String = "Way") -> Route {
        Route(name: name, points: line(corners))
    }

    static func waypoint(_ name: String, _ east: Double, _ north: Double, _ kind: Route.Waypoint.Kind? = nil) -> Route.Waypoint {
        let at = point(east, north)
        return Route.Waypoint(name: name, latitude: at.latitude, longitude: at.longitude, kind: kind)
    }

    static func units(_ point: Route.Point) -> Point {
        MapPlace(latitude: point.latitude, longitude: point.longitude).point
    }

    /// A map file of these ways, made like those of the phone. `zoom`: of the only tiles it has.
    static func map(_ ways: [[(Double, Double)]], name: String = "Ground", zoom: Int = 15) throws -> URL {
        let features = ways.map { way in
            Feature(kind: .trail, shape: .lines([way.map { units(point($0.0, $0.1)) }]))
        }
        let middle = units(point(0, 0)), side = Double(MapFile.units << (MapFile.closestZoom - zoom))
        let corner = (middle / side).rounded(.down)
        let area = Rectangle(z: zoom, x: Int(corner.x) - 3, y: Int(corner.y) - 3, width: 7, height: 7)
        let file = try MapMaker(rectangles: [area], usesFeet: false).file(features, MapMaker.Description(
            name: name, region: name, made: "2026-12-23", bbox: [19.9, 9.9, 20.1, 10.1],
            look: [Int(middle.x), Int(middle.y), 14], credits: ["Nobody"]))
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try file.write(to: url)
        return url
    }
}

/// A shelf with a watch that has asked for its plan and loaded what it names.
private func loaded(_ desk: Desk, _ watch: inout PretendWatch) -> [ReadRoute] {
    watch.askPlan()
    watch.loadRoutes()
    return watch.wanted.map { ReadRoute(watch.routes[$0.id]!.pieces) }
}

struct RouteTests {
    @Test func writesWhatARouteIsLike() async throws {
        let desk = try Desk()
        // 600 m east, climbing 60 m, then 400 m north, going down 20 m.
        var points = Ground.line([(0, 0), (600, 0), (600, 400)])
        for index in points.indices { points[index].height = index <= 60 ? Double(index) : 60 - Double(index - 60) / 2 }
        let route = Route(name: "Round of the long pond, the whole of it", points: points, waypoints: [
            Ground.waypoint("A spring with a very long name", 300, 30, .water),
            Ground.waypoint("Too far", 300, 400, .shelter),
            Ground.waypoint("Bench", 600, 200),
        ])
        await desk.shelf.addRoute(route, id: "one")
        var watch = PretendWatch(desk.shelf)
        let read = try #require(loaded(desk, &watch).first)

        #expect(read.name == "Round of the long pond, the whole of it")
        #expect(abs(read.metres - 1000) <= 3)
        let back = Route(name: "", points: route.points.reversed())
        let (climbed, dropped) = (try #require(route.ascent()), try #require(back.ascent()))
        #expect(read.up == Int(climbed.rounded()) && read.down == Int(dropped.rounded()))
        #expect(read.up == 60 && (15...20).contains(read.down))
        #expect(read.heights.count == 11 && read.heights.first == 0 && read.heights.last == 40)
        #expect(read.heights[5] == 50)
        let corners = [Ground.point(0, 0), Ground.point(600, 0), Ground.point(600, 400)].map {
            SIMD2<Int>(Ground.units($0).rounded(.toNearestOrAwayFromZero))
        }
        #expect(read.line == corners, "thinned to its corners")
        #expect(read.cues.map(\.kind) == [22, 20])
        #expect(read.cues.map(\.name) == ["A spring with a very lon", "Bench"])
        #expect(abs(read.cues[0].metres - 300) <= 2 && abs(read.cues[1].metres - 800) <= 3)
        let spring = Ground.units(Ground.point(300, 30))
        #expect(read.cues[0].x == Int(spring.x.rounded()) && read.cues[0].y == Int(spring.y.rounded()))
    }

    /// Pieces join, their boxes hold them, and the metres add up.
    @Test func cutsALongLineIntoPieces() async throws {
        let desk = try Desk()
        // A zigzag that no thinning takes apart: 700 corners.
        let route = Ground.route((0..<700).map { (Double($0) * 40, $0 % 2 == 0 ? 0 : 60) })
        await desk.shelf.addRoute(route, id: "zigzag")
        var watch = PretendWatch(desk.shelf)
        watch.size = 5000
        let read = try #require(loaded(desk, &watch).first)
        #expect(read.parts.count == 3 && read.parts.allSatisfy { $0.points.count <= 250 })
        #expect(read.line.count == 700 && watch.largestRouteAnswer <= 5000)
        var metres = 0.0
        for (index, part) in read.parts.enumerated() {
            if index > 0 { #expect(part.points.first == read.parts[index - 1].points.last) }
            let (west, north) = (part.points.map(\.x).min()!, part.points.map(\.y).min()!)
            #expect(part.west == west && part.north == north)
            #expect(part.width == part.points.map(\.x).max()! - west && part.height == part.points.map(\.y).max()! - north)
            #expect(part.metres == Int(metres.rounded()))
            let unit = RouteLine.unit(at: Double(part.north) + Double(part.height) / 2)
            for (from, to) in zip(part.points, part.points.dropFirst()) {
                metres += (Point(Double(to.x), Double(to.y)) - Point(Double(from.x), Double(from.y))).length * unit
            }
        }
        #expect(read.metres == Int(metres.rounded()))
    }

    @Test func thinsMoreThanThePiecesHold() async throws {
        let desk = try Desk()
        // 20,000 corners, 8 m from side to side.
        let points = (0..<20_000).map { Ground.point(Double($0) * 6, $0 % 2 == 0 ? 0 : 8) }
        await desk.shelf.addRoute(Route(name: "Saw", points: points), id: "saw")
        var watch = PretendWatch(desk.shelf)
        let read = try #require(loaded(desk, &watch).first)
        #expect(read.parts.count <= 64 && read.parts.allSatisfy { $0.points.count <= 250 })
        #expect(read.line.count < 16_000 && read.line.first != read.line.last)
        #expect(watch.wanted[0].pieces == read.parts.count + 1)
    }

    @Test func putsPointsIntoLongSteps() async throws {
        let desk = try Desk()
        await desk.shelf.addRoute(Route(name: "Far", points: [Ground.point(0, 0), Ground.point(500_000, 100)]), id: "far")
        var watch = PretendWatch(desk.shelf)
        let read = try #require(loaded(desk, &watch).first)
        #expect(read.line.count > 2 && abs(read.metres - 500_000) < 1500)
        #expect(read.parts.allSatisfy { $0.width < 65_535 })
    }

    @Test func leavesCuesOutUntilPieceZeroFits() async throws {
        let desk = try Desk()
        var route = Ground.route([(0, 0), (6000, 0)], name: String(repeating: "é", count: 40))
        route.waypoints = (0..<120).map { Ground.waypoint("A place with a long name \($0)", Double($0) * 25, 0, .water) }
            + (0..<120).map { Ground.waypoint("A turn with a long name \($0)", Double($0) * 25 + 10, 0, .left) }
        await desk.shelf.addRoute(route, id: "many")
        var watch = PretendWatch(desk.shelf)
        watch.size = 5000
        let read = try #require(loaded(desk, &watch).first)
        #expect(watch.routes[watch.wanted[0].id]!.pieces[0].count <= 4900 && watch.largestRouteAnswer <= 5000)
        #expect(read.name == String(repeating: "é", count: 20), "cut at whole characters")
        #expect(read.cues.filter { $0.kind == 3 }.count == 120, "turns stay")
        let places = read.cues.filter { $0.kind == 22 }
        #expect(places.count > 0 && places.count < 120)
        #expect(places.first!.metres < 1000 && places.last!.metres > 2000, "spread along the way")
        #expect(read.cues.map(\.metres) == read.cues.map(\.metres).sorted())
    }

    @Test func givesOnePieceAtLeast() async throws {
        let desk = try Desk()
        await desk.shelf.addRoute(Ground.route((0..<600).map { (Double($0) * 40, $0 % 2 == 0 ? 0 : 60) }), id: "a")
        var watch = PretendWatch(desk.shelf)
        watch.askPlan()
        let id = watch.wanted[0].id
        #expect(watch.bytes("route?id=\(id)&n=1&size=1000")?[3] == 1)
        #expect(watch.bytes("route?id=\(id)&n=1&size=5000")?[3] == 3)
        #expect(watch.ask("route?id=\(id)&n=\(watch.wanted[0].pieces)&size=5000") == .status(404))
        #expect(watch.ask("route?id=ffffffff&n=0&size=5000") == .status(404))
        for bad in ["route?id=\(id)&n=0", "route?id=\(id)&size=5000", "route?n=0&size=5000",
                    "plan?size=5000&have=&routes=abc", "route?map=a1b2c3d4"] {
            #expect(watch.ask(bad) == .status(400), "\(bad)")
        }
    }

    @Test func bringsARouteToTheWatch() async throws {
        let desk = try Desk()
        var events = desk.shelf.events().makeAsyncIterator()
        #expect(desk.shelf.takesRoutes == nil && desk.shelf.routes.isEmpty && !desk.shelf.isWaitingForWatch)
        await desk.shelf.addRoute(Ground.route((0..<600).map { (Double($0) * 40, $0 % 2 == 0 ? 0 : 60) }, name: "Long"), id: "long")
        #expect(await events.next() == .changed)
        await desk.shelf.addRoute(Ground.route([(0, 0), (0, 500)], name: "Short"), id: "short")
        #expect(desk.shelf.routes.map(\.name) == ["Short", "Long"], "newest first")
        #expect(desk.shelf.routes.map(\.state) == [.waiting, .waiting] && desk.shelf.isWaitingForWatch)

        var watch = PretendWatch(desk.shelf)
        watch.size = 2000
        watch.askPlan()
        #expect(desk.shelf.takesRoutes == true && watch.wanted.map(\.pieces) == [2, 4])
        watch.loadRoutes(3)
        guard case .sending(let share) = desk.shelf.routes[1].state else { Issue.record("not sending"); return }
        #expect(share > 0 && share < 1)
        watch.askPlan()
        #expect(desk.shelf.routes[0].state == .onWatch)
        watch.loadRoutes()
        watch.askPlan()
        #expect(desk.shelf.routes.map(\.state) == [.onWatch, .onWatch] && !desk.shelf.isWaitingForWatch)
    }

    @Test func tellsAnOlderOutlandNothingOfRoutes() async throws {
        let desk = try Desk()
        await desk.shelf.addRoute(Ground.route([(0, 0), (0, 500)]), id: "a")
        var watch = PretendWatch(desk.shelf)
        watch.app = 10
        watch.askPlan()  // reads the answer to its end: no rows of routes
        #expect(desk.shelf.takesRoutes == false && desk.shelf.routes.map(\.state) == [.waiting])
    }

    @Test func replacesByTheSameName() async throws {
        let desk = try Desk()
        await desk.shelf.addRoute(Ground.route([(0, 0), (0, 500)]), id: "a")
        var watch = PretendWatch(desk.shelf)
        watch.size = 1000
        _ = loaded(desk, &watch)
        let old = watch.wanted[0]
        await desk.shelf.addRoute(Ground.route((0..<600).map { (Double($0) * 40, $0 % 2 == 0 ? 0 : 60) }), id: "a")
        #expect(desk.shelf.routes.count == 1 && desk.shelf.routes[0].state == .waiting)
        watch.askPlan()
        #expect(watch.wanted.count == 1 && watch.wanted[0].key == old.key && watch.wanted[0].id != old.id)
        #expect(watch.removedRoutes == [old.id])
        watch.loadRoutes(1)
        watch.askPlan()
        #expect(watch.routes[old.id] != nil && watch.removedRoutes == [old.id], "kept until the new one is complete")
        watch.loadRoutes()
        #expect(watch.routes[old.id] == nil)
        watch.askPlan()
        #expect(watch.removedRoutes.isEmpty, "said once it is gone")

        // The same again is the same content: nothing to remove.
        await desk.shelf.addRoute(Ground.route((0..<600).map { (Double($0) * 40, $0 % 2 == 0 ? 0 : 60) }), id: "a")
        watch.askPlan()
        #expect(watch.removedRoutes.isEmpty && desk.shelf.routes[0].state == .onWatch)
    }

    @Test func removesARoute() async throws {
        let desk = try Desk()
        await desk.shelf.addRoute(Ground.route([(0, 0), (0, 500)]), id: "a")
        var watch = PretendWatch(desk.shelf)
        _ = loaded(desk, &watch)
        let id = watch.wanted[0].id
        desk.shelf.removeRoute("a")
        desk.shelf.removeRoute("unknown")
        #expect(desk.shelf.routes.isEmpty && desk.shelf.isWaitingForWatch)
        try desk.reopen()
        watch = { var next = PretendWatch(desk.shelf); next.routes = watch.routes; return next }()
        watch.askPlan()
        #expect(watch.removedRoutes == [id] && watch.wanted.isEmpty && watch.routes.isEmpty)
        watch.askPlan()
        #expect(watch.removedRoutes.isEmpty && !desk.shelf.isWaitingForWatch)
        let left = try FileManager.default.contentsOfDirectory(atPath: desk.folder.path)
        #expect(left == ["shelf.json"])
    }

    @Test func keepsRoutesOverALaunch() async throws {
        let desk = try Desk()
        await desk.shelf.addRoute(Ground.route([(0, 0), (0, 500)], name: "One"), id: "one")
        await desk.shelf.addRoute(Ground.route([(0, 0), (500, 0)], name: "Two"), id: "two")
        await desk.shelf.addRoute(Ground.route([(0, 0), (500, 500)], name: "Three"), id: "three")
        var watch = PretendWatch(desk.shelf)
        let before = loaded(desk, &watch).map(\.line)
        watch.askPlan()
        let shown = desk.shelf.routes
        try desk.reopen()
        #expect(desk.shelf.routes == shown && desk.shelf.takesRoutes == true)

        let entries = try #require(desk.shelf.state.withLock { $0.memory.routes })
        let folder = desk.folder
        try Data("no route".utf8).write(to: MapShelf.routeURL(entries[0].key, folder))  // Three
        try FileManager.default.removeItem(at: MapShelf.routeURL(entries[1].key, folder))  // Two
        try Data([0, 9, 1]).write(to: MapShelf.piecesURL(entries[2].key, folder))  // One
        try desk.reopen()
        await desk.shelf.routesSettled()
        #expect(desk.shelf.routes.map(\.name) == ["One"])
        var next = PretendWatch(desk.shelf)
        #expect(loaded(desk, &next).map(\.line) == [before[2]], "its pieces are made again")
    }

    @Test func loadsAShelfFromBeforeRoutes() throws {
        let desk = try Desk()
        try desk.shelf.add(try MadeUpMap().write())
        let file = desk.folder.appending(path: "shelf.json")
        var saved = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        saved["routes"] = nil
        saved["leavingRoutes"] = nil
        var watch = try #require(saved["watch"] as? [String: Any])
        watch["routes"] = nil
        watch["hasAsked"] = nil
        saved["watch"] = watch
        try JSONSerialization.data(withJSONObject: saved).write(to: file)
        try desk.reopen()
        #expect(desk.shelf.maps.count == 1 && desk.shelf.routes.isEmpty && desk.shelf.takesRoutes == nil)
    }

    @Test func ignoresWhatIsNoLine() async throws {
        let desk = try Desk(), here = Ground.point(0, 0)
        for points in [[], [here], [here, here, here], [here, Route.Point(latitude: .nan, longitude: 10)]] {
            await desk.shelf.addRoute(Route(name: "No", points: points), id: "no")
        }
        #expect(desk.shelf.routes.isEmpty)
    }

    /// Files of any origin: nothing here may crash.
    @Test func takesAnything() async throws {
        let desk = try Desk()
        let odd: [[Route.Point]] = [
            [.init(latitude: 90, longitude: 0), .init(latitude: -90, longitude: 0)],
            [.init(latitude: 10, longitude: 179.999), .init(latitude: 10.001, longitude: -179.999),
             .init(latitude: 10.002, longitude: -179.998)],
            [.init(latitude: 0, longitude: -180), .init(latitude: 0, longitude: 180), .init(latitude: 1, longitude: 0)],
            [.init(latitude: 1e300, longitude: 1e300, height: .infinity), .init(latitude: -5, longitude: 725, height: -1e300),
             .init(latitude: 5, longitude: .infinity), .init(latitude: 5, longitude: 5, height: .nan)],
            Ground.line([(0, 0), (1000, 0), (0, 0)]),
        ]
        for (index, points) in odd.enumerated() {
            var route = Route(name: String(repeating: "👨‍👩‍👧", count: 100), points: points)
            route.waypoints = [.init(name: "x", latitude: .nan, longitude: 0), .init(name: "y", latitude: 1e300, longitude: -1e300)]
            await desk.shelf.addRoute(route, id: "\(index)")
        }
        #expect(desk.shelf.routes.count == odd.count)
        var watch = PretendWatch(desk.shelf)
        let read = loaded(desk, &watch)
        #expect(read.count == odd.count)
        #expect(read[0].metres > 1900, "out and back stays")
        try desk.reopen()
        #expect(desk.shelf.routes.count == odd.count)
    }
}

struct TurnTests {
    /// The cues of a route on a map of these ways, as kind and metres.
    private func cues(_ route: Route, on ways: [[(Double, Double)]], zoom: Int = 15) async throws -> [ReadRoute.Mark] {
        let desk = try Desk()
        try desk.shelf.add(try Ground.map(ways, zoom: zoom))
        await desk.shelf.addRoute(route, id: "a")
        var watch = PretendWatch(desk.shelf)
        return try #require(loaded(desk, &watch).first).cues
    }

    private let cross: [[(Double, Double)]] = [[(0, -400), (0, 400)], [(-400, 0), (400, 0)]]

    @Test(arguments: [15, 16])
    func turnsAtACrossRoad(zoom: Int) async throws {
        let found = try await cues(Ground.route([(0, -300), (0, 0), (-300, 0)]), on: cross, zoom: zoom)
        #expect(found.map(\.kind) == [3] && abs(found[0].metres - 300) <= 8 && found[0].name == "")
    }

    @Test func saysNothingWhereTheLineCrossesStraight() async throws {
        #expect(try await cues(Ground.route([(0, -300), (0, 300)]), on: cross).isEmpty)
    }

    /// The straight way has a twin 40 degrees to the right: "slightly left".
    @Test func tellsAForkApart() async throws {
        let angle = 40 * Double.pi / 180
        let ways: [[(Double, Double)]] = [[(0, -300), (0, 0), (0, 300)], [(0, 0), (300 * sin(angle), 300 * cos(angle))]]
        let found = try await cues(Ground.route([(0, -300), (0, 300)]), on: ways)
        #expect(found.map(\.kind) == [2] && abs(found[0].metres - 300) <= 8)
    }

    @Test func saysNothingAtABendWithoutAJunction() async throws {
        let way: [(Double, Double)] = [(0, -300), (0, 0), (-300, 0)]
        #expect(try await cues(Ground.route(way), on: [way]).isEmpty)
    }

    @Test func saysNothingBesideAParallelRoad() async throws {
        let ways: [[(Double, Double)]] = [[(0, -300), (0, 300)], [(20, -300), (20, 300)], [(20, 0), (200, 0)]]
        #expect(try await cues(Ground.route([(0, -300), (0, 300)]), on: ways).isEmpty)
    }

    /// A recorded track beside the map's way: the way itself is no branch, and the turn is still found.
    @Test(arguments: [-8.0, 8.0])
    func findsTheTurnOfATrackBesideTheWay(off: Double) async throws {
        let track = Ground.route([(off, -300), (off, off), (-300, off)])
        #expect(try await cues(track, on: cross).map(\.kind) == [3])
        let along = Ground.route([(off, -300), (off, 300)])
        #expect(try await cues(along, on: [[(0, -300), (0, 300)], [(0, 0), (300, 0)]]).isEmpty)
    }

    @Test func saysEveryPassOfAJunction() async throws {
        // North to the cross road, east and back, then on to the north.
        let route = Ground.route([(0, -300), (0, 0), (200, 0), (0, 0), (0, 300)])
        let found = try await cues(route, on: cross)
        #expect(found.map(\.kind) == [6, 6])
    }

    /// Paths often join a few metres apart: that is one junction.
    @Test func turnsOnceWhereTheWaysJoinApart() async throws {
        let ways: [[(Double, Double)]] = [[(0, -300), (0, 300)], [(-300, -5), (0, -5)], [(0, 5), (300, 5)]]
        #expect(try await cues(Ground.route([(0, -300), (0, -5), (-300, -5)]), on: ways).map(\.kind) == [3])
        #expect(try await cues(Ground.route([(0, -300), (0, 300)]), on: ways).isEmpty)
    }

    /// A recording wobbles; the angle of the turn is the map's.
    @Test func turnsTheSameForAWobblingTrack() async throws {
        var points = Ground.line([(0, -300), (0, 0), (-300, 0)])
        for index in points.indices {
            points[index].latitude += 4 * sin(Double(index) * 2.1) / Ground.degree
            points[index].longitude += 4 * cos(Double(index) * 3.7) / Ground.degree
        }
        #expect(try await cues(Route(name: "Way", points: points), on: cross).map(\.kind) == [3])
    }

    @Test func keepsTheTurnsOfTheFile() async throws {
        var route = Ground.route([(0, -300), (0, 0), (-300, 0)])
        route.waypoints = [Ground.waypoint("Home", -200, 0, .sharpRight)]
        let found = try await cues(route, on: cross)
        #expect(found.map(\.kind) == [7] && found[0].name == "Home")
    }

    /// The turns of a file come in the order of the way, also where the line passes a place twice.
    @Test func ordersTheTurnsOfAFile() async throws {
        var route = Ground.route([(0, 0), (500, 0), (0, 5)])
        route.waypoints = [
            Ground.waypoint("Turn", 500, 0, .turnBack), Ground.waypoint("Gate", 200, 2, .left),
            Ground.waypoint("Water", 200, -5, .water),
        ]
        let found = try await cues(route, on: [])
        #expect(found.map(\.name) == ["Water", "Turn", "Gate"])
        #expect(found[2].metres > 500 && found[0].metres < 500)
    }

    /// A map that comes later gives a route its turns, as another content; without it they go again.
    @Test func findsTurnsAgainWhenTheMapsChange() async throws {
        let desk = try Desk()
        await desk.shelf.addRoute(Ground.route([(0, -300), (0, 0), (-300, 0)]), id: "a")
        var watch = PretendWatch(desk.shelf)
        #expect(loaded(desk, &watch)[0].cues.isEmpty)
        let plain = watch.wanted[0]

        let info = try desk.shelf.add(try Ground.map(cross))
        await desk.shelf.routesSettled()
        #expect(desk.shelf.routes[0].state == .waiting)
        watch.askPlan()
        #expect(watch.removedRoutes == [plain.id] && watch.wanted.map(\.key) == [plain.key])
        watch.loadRoutes()
        let turned = watch.wanted[0]
        #expect(ReadRoute(watch.routes[turned.id]!.pieces).cues.map(\.kind) == [3] && watch.routes[plain.id] == nil)

        desk.shelf.remove(info.id)
        await desk.shelf.routesSettled()
        watch.askPlan()
        #expect(watch.wanted.map(\.id) == [plain.id] && watch.removedRoutes == [turned.id])
    }

    /// The app was ended before the turns were found again: the next launch does it.
    @Test func findsTurnsAgainAfterALaunch() async throws {
        let desk = try Desk()
        await desk.shelf.addRoute(Ground.route([(0, -300), (0, 0), (-300, 0)]), id: "a")
        try desk.shelf.add(try Ground.map(cross))
        await desk.shelf.routesSettled()
        desk.shelf.change { $0.memory.routes?[0].stale = 1 }
        try desk.reopen()
        await desk.shelf.routesSettled()
        var watch = PretendWatch(desk.shelf)
        #expect(loaded(desk, &watch)[0].cues.map(\.kind) == [3])
        #expect(desk.shelf.state.withLock { $0.memory.routes?[0].stale } == nil)
    }
}
