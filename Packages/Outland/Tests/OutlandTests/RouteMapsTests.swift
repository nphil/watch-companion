import Foundation
import Testing
import WatchLink
@testable import Outland

struct RouteMapsTests {
    private static let latitude = 20.0, longitude = 10.0
    private static let degree = 40_075_016.7 / 360

    /// Kilometres east and north of a made-up place, where there is nothing.
    private static func point(_ east: Double, _ north: Double) -> Route.Point {
        Route.Point(latitude: latitude + north * 1000 / degree,
                    longitude: longitude + east * 1000 / degree / cos(latitude * .pi / 180))
    }

    private static func route(_ corners: [(Double, Double)]) -> Route {
        Route(name: "Way", points: corners.map { point($0.0, $0.1) })
    }

    private static func units(_ point: Route.Point) -> Point {
        MapPlace(latitude: point.latitude, longitude: point.longitude).point
    }

    /// A map of the land between two corners, or a little more, with a trail from one to the other.
    private static func map(_ name: String, from: (Double, Double), to: (Double, Double), made: String = "2026-12-23") throws -> URL {
        let side = Double(MapFile.units << (MapFile.closestZoom - 15))
        let west = units(point(from.0, to.1)) / side, east = units(point(to.0, from.1)) / side
        let area = Rectangle(z: 15, x: Int(west.x), y: Int(west.y), width: Int(east.x) - Int(west.x) + 1,
                             height: Int(east.y) - Int(west.y) + 1)
        let trail = Feature(kind: .trail, shape: .lines([[west * side, east * side]]))
        let file = try MapMaker(rectangles: [area], usesFeet: false).file([trail], MapMaker.Description(
            name: name, region: name, made: made, bbox: [19, 9, 21, 11], look: [0, 0, 14], credits: ["Nobody"]))
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try file.write(to: url)
        return url
    }

    /// Every place of the way, 50 m apart, that none of the areas made around `places` shows.
    private static func open(_ corners: [(Double, Double)], _ places: [MapPlace]) -> Int {
        let areas = places.map { AreaMaker.area(around: $0.point).closer(15) }
        return zip(corners, corners.dropFirst()).reduce(0) { open, leg in
            let (from, to) = leg, steps = Int(max(abs(to.0 - from.0), abs(to.1 - from.1)) * 20)
            return open + (0...steps).count { step in
                let share = Double(step) / Double(steps)
                let at = units(point(from.0 + (to.0 - from.0) * share, from.1 + (to.1 - from.1) * share)) / Double(MapFile.units * 2)
                return !areas.contains { $0.index(of: Tile(z: 15, x: Int(at.x), y: Int(at.y))) != nil }
            }
        }
    }

    @Test func namesTheMapsInTheOrderOfTheWay() throws {
        let desk = try Desk()
        try desk.shelf.add(Self.map("East", from: (5, -2), to: (12, 2)))
        try desk.shelf.add(Self.map("West", from: (-2, -2), to: (6, 2)))
        try desk.shelf.add(Self.map("Elsewhere", from: (0, 20), to: (5, 25)))
        #expect(desk.shelf.land(along: Self.route([(0, 0), (10, 0)])).maps.map(\.info.name) == ["West", "East"])
        #expect(desk.shelf.land(along: Self.route([(10, 0), (0, 0)])).maps.map(\.info.name) == ["East", "West"])
        let short = desk.shelf.land(along: Self.route([(1, 0), (3, 1), (1, 0)]))
        #expect(short.maps.map(\.info.name) == ["West"] && short.missing.isEmpty)
    }

    /// Two points far apart are still a way through what lies between them.
    @Test(arguments: [[(0.0, 0.0), (8, 0)], [(0, 0), (60, 0)], [(0, 0), (30, 25), (0, 0)], [(0, 0), (4, 4), (0, 4), (4, 0)]])
    func closesEveryGap(corners: [(Double, Double)]) throws {
        let land = try Desk().shelf.land(along: Self.route(corners))
        #expect(land.maps.isEmpty && !land.missing.isEmpty)
        #expect(Self.open(corners, land.missing) == 0)
        // One is about 17 km wide, and the land beside the way has to be on it too.
        let length = zip(corners, corners.dropFirst()).reduce(0) { $0 + hypot($1.1.0 - $1.0.0, $1.1.1 - $1.0.1) }
        #expect(land.missing.count <= Int(length / 10) + 1)
    }

    @Test func asksOnlyForWhatIsMissing() throws {
        let desk = try Desk(), corners = [(0.0, 0.0), (20, 0)]
        try desk.shelf.add(Self.map("West", from: (-2, -2), to: (9, 2)))
        let land = desk.shelf.land(along: Self.route(corners))
        #expect(land.maps.map(\.info.name) == ["West"] && land.missing.count == 1)
        #expect(Self.open([(9, 0), (20, 0)], land.missing) == 0)
    }

    /// The map that is on the watch serves, also when the phone has a newer one.
    @Test func prefersWhatIsOnTheWatch() async throws {
        let desk = try Desk(), way = Self.route([(0, 0), (3, 0)])
        try desk.shelf.add(Self.map("Old", from: (-3, -3), to: (5, 3), made: "2026-01-01"))
        desk.shelf.pretendLoaded()
        try desk.shelf.add(Self.map("New", from: (-4, -4), to: (6, 4), made: "2026-12-01"))
        let land = desk.shelf.land(along: way)
        #expect(land.maps.map(\.info.name) == ["Old"] && land.maps.first?.state == .onWatch)

        await desk.shelf.addRoute(way, id: "way")
        #expect(desk.shelf.routes.map(\.state) == [.waiting] && desk.shelf.takesRoutes == true)
        desk.shelf.pretendLoaded()
        #expect(desk.shelf.routes.map(\.state) == [.onWatch] && !desk.shelf.isWaitingForWatch)
    }

    /// Without room for all maps on the watch, those of the route get it.
    @Test func bringsTheMapsOfARouteFirst() throws {
        let files = try [("West", 0.0), ("East", 6), ("Farther", 40)].map { name, east in
            try Self.map(name, from: (east - 2, -2), to: (east + 2, 2))
        }
        let bytes = try files.map { try MapFile($0) }.map { file in
            file.rectangles.indices.reduce(0) { $0 + file.size(ofLevel: $1) }
        }
        let desk = try Desk(room: bytes[0] + bytes[1])
        for file in files.reversed() { try desk.shelf.add(file) }
        let way = Self.route([(0, 0), (6, 0)])
        #expect(desk.shelf.land(along: way).maps.map(\.state).contains(.onPhone))
        desk.shelf.bringFirst(desk.shelf.land(along: way).maps.map(\.id))
        #expect(desk.shelf.maps.map(\.info.name) == ["West", "East", "Farther"])
        #expect(desk.shelf.land(along: way).maps.map(\.state) == [.waiting, .waiting])
        desk.shelf.setForWatch(desk.shelf.maps[0].id, false)
        desk.shelf.bringFirst([desk.shelf.maps[0].id, "unknown"])
        #expect(desk.shelf.maps[0].isForWatch && desk.shelf.maps.count == 3)
    }

    /// The first ones along the way, so that the maps begin where the way does.
    @Test func beginsAtTheStartOfAWayAcrossACountry() throws {
        let desk = try Desk(), corners = (0...300).map { (Double($0) * 10, $0 % 2 == 0 ? 0.0 : 4) }
        var land = RouteLand()
        let took = ContinuousClock().measure { land = desk.shelf.land(along: Self.route(corners)) }
        print("Maps along 3,200 km: \(took)")
        #expect(land.missing.count == 50 && Self.open(Array(corners.prefix(40)), land.missing) == 0)
        #expect(took < .seconds(10))
    }

    @Test func standsWhatIsNoWay() throws {
        let shelf = try Desk().shelf
        #expect(shelf.land(along: Route(name: "", points: [])) == RouteLand())
        #expect(shelf.land(along: Self.route([(0, 0)])).missing.count == 1)
        for edge in [180.0, -180] {
            let points = [Route.Point(latitude: 0, longitude: edge), Route.Point(latitude: 85, longitude: edge)]
            #expect(!shelf.land(along: Route(name: "", points: points)).missing.isEmpty)
        }
        // Broken files hold places all over the world.
        var dice = SystemRandomNumberGenerator()
        let anywhere = (0..<20_000).map { _ in
            Route.Point(latitude: .random(in: -90...90, using: &dice), longitude: .random(in: -180...180, using: &dice))
        }
        #expect(shelf.land(along: Route(name: "", points: anywhere)).missing.count <= 50)
    }
}
