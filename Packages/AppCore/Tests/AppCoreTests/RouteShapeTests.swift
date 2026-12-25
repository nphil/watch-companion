import Foundation
import Outland
import Testing
import Trails
import WatchLink
@testable import AppCore

@Suite struct RouteShapeTests {
    /// North from 45 degrees, a point every 100 m.
    private func route(_ heights: [Double?]) -> Route {
        Route(name: "Way", points: heights.enumerated().map { i, height in
            Route.Point(latitude: 45 + Double(i) * 100 / 111_195, longitude: 10, height: height)
        })
    }

    @Test func aFingerFindsItsPlaceHeightAndTime() throws {
        // 2 km up 200 m, then 2 km flat.
        let shape = RouteShape(route((0...40).map { 100 + min(Double($0), 20) * 10 }))
        #expect(abs(shape.metres - 4000) < 5)
        let half = try #require(shape.place(at: 1050))
        #expect(abs((half.latitude - 45) * 111_195 - 1050) < 1 && half.longitude == 10)
        #expect(abs((shape.height(at: 1050) ?? 0) - 205) < 0.5)
        #expect(abs((shape.slope(at: 1000) ?? 0) - 0.1) < 0.005 && abs(shape.slope(at: 3000) ?? 1) < 0.001)
        #expect(shape.slopes.count == 26 && abs(shape.slopes[5] - 0.1) < 0.005 && shape.slopes[20] < 0.001)
        // Down the same hill.
        #expect(abs((RouteShape(route((0...20).map { 300 - Double($0) * 10 })).slope(at: 1000) ?? 0) + 0.1) < 0.005)
        let whole = try #require(shape.profile), first = try #require(shape.seconds(to: 2000))
        // Uphill takes longer, and the end takes as long as the whole.
        #expect(first > whole.seconds / 2 && first < whole.seconds)
        #expect(abs((shape.seconds(to: 4000) ?? 0) - whole.seconds) < 1 && shape.seconds(to: 0) == 0)
        let times = stride(from: 0.0, through: 4000, by: 50).compactMap(shape.seconds)
        #expect(times == times.sorted())
    }

    @Test func beyondItsEndsItStaysThere() {
        let shape = RouteShape(route([100, 200, 300]))
        #expect(shape.place(at: -50) == shape.line.first && shape.place(at: 9999) == shape.line.last)
        #expect(shape.height(at: 9999) == 300 && shape.slope(at: 9999) != nil)
    }

    @Test func withoutHeightsThereIsStillALine() {
        let shape = RouteShape(route([nil, nil, nil]))
        #expect(shape.profile == nil && shape.hills.isEmpty && shape.slopes.isEmpty)
        #expect(shape.height(at: 100) == nil && shape.seconds(to: 100) == nil && shape.place(at: 100) != nil)
        #expect(RouteShape(Route(name: "", points: [])).place(at: 0) == nil)
        // One height is no profile.
        #expect(RouteShape(route([nil, 200, nil])).profile == nil)
    }

    @Test func aLongRouteIsThinnedAndKeepsItsFigures() throws {
        let heights = (0...6000).map { 500 + 300 * sin(Double($0) / 200) }
        let shape = RouteShape(route(heights))
        #expect(shape.line.count <= 700 && shape.hills.count <= 300 && shape.slopes.count == 60)
        let profile = try #require(shape.profile)
        #expect(profile.up == TrailProfile(heights.enumerated().map { .init(at: Double($0.offset) * 100, metres: $0.element) }).up)
        #expect(abs((shape.seconds(to: shape.metres) ?? 0) - profile.seconds) < 1)
    }

    @Test func aSavedTrailIsKnownAgain() async throws {
        let folder = URL.temporaryDirectory.appending(path: "trail-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = Shelf<SavedRoute>(folder: folder)
        let trail = try await shelf.add(route([1, 2]), trail: "ridge|both"), other = try await shelf.add(route([1, 2]))
        #expect(trail.trail == "ridge|both" && other.trail == nil)
        // Kept, and lists from before this was known can still be read.
        #expect(await Shelf<SavedRoute>(folder: folder).items == [other, trail])
        let list = folder.appending(path: "routes.json")
        let old = try String(contentsOf: list, encoding: .utf8).replacingOccurrences(of: ",\"trail\":\"ridge|both\"", with: "")
            .replacingOccurrences(of: "\"trail\":\"ridge|both\",", with: "")
        #expect(!old.contains("ridge"))
        try old.write(to: list, atomically: true, encoding: .utf8)
        #expect(await Shelf<SavedRoute>(folder: folder).items.map(\.trail) == [nil, nil])
    }
}
