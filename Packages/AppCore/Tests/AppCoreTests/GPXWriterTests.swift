import Foundation
import Testing
import WatchData
import WatchLink
@testable import AppCore

@Suite struct GPXWriterTests {
    @Test func whatIsWrittenCanBeRead() throws {
        let places = Route.Waypoint.Kind.allCases.enumerated().map { index, kind in
            Route.Waypoint(name: "Spot \(index)", latitude: 45 + Double(index) / 1000, longitude: 10, kind: kind)
        }
        let route = Route(name: "Rock & \"Roll\" <Trail>\n é", sport: .hiking, points: [
            .init(latitude: 45.1234567, longitude: -10.7654321, height: 1234.56), .init(latitude: 45.13, longitude: -10.75, height: -3.2),
            .init(latitude: 45.14, longitude: 179.999999),
        ], waypoints: places + [.init(name: "Old oak", latitude: 45, longitude: 10.5)])
        let read = try #require(GPX.route(GPX.data(of: route, creator: "A & B")))
        #expect(read.name == "Rock & \"Roll\" <Trail> é" && read.sport == .hiking)
        #expect(read.points.map(\.latitude) == [45.123457, 45.13, 45.14] && read.points.map(\.longitude) == [-10.765432, -10.75, 179.999999])
        #expect(read.points.map(\.height) == [1234.6, -3.2, nil])
        #expect(read.waypoints.map(\.kind) == route.waypoints.map(\.kind) && read.waypoints.map(\.name) == route.waypoints.map(\.name))
    }

    @Test func aRouteWithoutAnythingButItsLine() throws {
        let route = Route(name: "", points: [.init(latitude: 1, longitude: 2), .init(latitude: 1.1, longitude: 2)])
        let read = try #require(GPX.route(GPX.data(of: route, creator: "App")))
        #expect(read.points == route.points && read.waypoints.isEmpty && read.sport == .generic)
    }

    @Test func aLongOneIsQuick() {
        let points = (0..<20_000).map { Route.Point(latitude: 45 + Double($0) / 1e5, longitude: 10, height: Double($0 % 900)) }
        let start = ContinuousClock.now
        #expect(GPX.data(of: Route(name: "Long", points: points), creator: "App").count > 1_000_000)
        #expect(start.duration(to: .now) < .seconds(8), "in a debug build")
    }
}
