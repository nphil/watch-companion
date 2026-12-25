import Foundation
import Outland
import Testing
import WatchLink
@testable import Trails

@Suite struct TrailListTests {
    /// A straight trail from one place to another, in metres east and north of the middle.
    private func trail(_ id: String, _ from: (Double, Double), _ to: (Double, Double), kind: Trail.Kind = .path,
                       isLoop: Bool = false) -> Trail {
        Trail(id: id, name: id, kind: kind, way: [place(from.0, from.1), place(to.0, to.1)], isLoop: isLoop)
    }

    private let land = TrailRegion(around: place(0, 0), metres: 10_000)

    @Test func theNearestComesFirst() {
        // The line of `beside` passes 300 m north of the person; its ends are far.
        let list = TrailList([trail("far", (4000, 4000), (6000, 4000)), trail("beside", (-5000, 300), (5000, 300)),
                              trail("near", (1000, 0), (3000, 0))], near: land, person: place(0, 0))
        #expect(list.rows.map(\.id) == ["beside", "near", "far"])
        #expect(abs((list.rows[0].away ?? 0) - 300) < 1 && abs((list.rows[1].away ?? 0) - 1000) < 1)
    }

    @Test func elsewhereTheMiddleOfTheLandCounts() {
        let found = [trail("edge", (8000, 0), (9000, 0)), trail("middle", (500, 0), (1500, 0))]
        let list = TrailList(found, near: land, person: place(30_000, 0))
        #expect(list.rows.map(\.id) == ["middle", "edge"])
        // Still told how far it is, until it is a journey.
        #expect(abs((list.rows[0].away ?? 0) - 28_500) < 60)
        #expect(TrailList(found, near: land, person: place(-900_000, 0)).rows.allSatisfy { $0.away == nil })
        #expect(TrailList(found, near: land, person: nil).rows.allSatisfy { $0.away == nil })
    }

    @Test func aFewStepsAreNoTrail() {
        let list = TrailList([trail("link", (0, 0), (700, 0)), trail("trail", (0, 0), (900, 0))], near: land, person: nil)
        #expect(list.rows.map(\.id) == ["trail"])
        #expect(TrailList().rows.isEmpty && !TrailList().hasLoops && !TrailList().hasTracks)
    }

    @Test func filteringLeavesWhatWasAskedFor() {
        let list = TrailList([trail("path", (0, 0), (2000, 0)), trail("loop", (0, 0), (9000, 0), isLoop: true),
                              trail("road", (0, 0), (5000, 0), kind: .track)], near: land, person: nil)
        #expect(list.hasLoops && list.hasTracks)
        var filter = TrailFilter()
        // Roads only when asked for.
        #expect(Set(list.rows(filter).map(\.id)) == ["path", "loop"])
        filter.withTracks = true
        #expect(list.rows(filter).count == 3)
        // There and back it is ten kilometres.
        filter.length = 9500..<10_500
        #expect(list.rows(filter).map(\.id) == ["road"])
        filter.length = 4500..<Double.infinity
        filter.onlyLoops = true
        #expect(list.rows(filter).map(\.id) == ["loop"])
    }

    @Test func loopsAreOnlyAChoiceBesideOthers() {
        #expect(!TrailList([trail("loop", (0, 0), (2000, 0), isLoop: true)], near: land, person: nil).hasLoops)
    }

    @Test func aSearchCoversWhatItCovers() {
        let half = TrailRegion(around: place(10_000, 0), metres: 10_000)
        #expect(abs(half.share(in: land) - 0.5) < 0.01)
        #expect(land.share(in: land) == 1)
        #expect(TrailRegion(around: place(50_000, 0), metres: 10_000).share(in: land) == 0)
        // Closer in on the same land: all of it was searched.
        #expect(TrailRegion(around: place(2000, 2000), metres: 1000).share(in: land) == 1)
        #expect(abs(land.size.up - 20_000) < 30 && abs(land.size.across - 20_000) < 30)
    }

    @Test func landIsCutToASizeWorthSearching() {
        func size(_ land: TrailRegion) -> [Int] { [land.size.up, land.size.across].map { Int(($0 / 100).rounded()) } }
        #expect(size(TrailRegion(around: place(0, 0), metres: 500).fit(10_000...45_000)) == [100, 100])
        #expect(size(land.fit(10_000...45_000)) == [200, 200])
        // A phone's whole screen: as wide as before, not so long.
        let screen = TrailRegion(south: 44.6, west: land.west, north: 45.4, east: land.east)
        #expect(size(screen.fit(10_000...45_000)) == [450, 200] && size(screen.square) == [200, 200])
        #expect(abs(screen.square.share(in: land) - 1) < 0.001 && screen.share(in: land) < 0.3)
        #expect(abs(screen.fit(10_000...45_000).middle.latitude - 45) < 1e-9)
    }

    @Test func aPlaceIsInTheLandOrNot() {
        #expect(land.contains(place(9000, -9000)) && !land.contains(place(11_000, 0)))
    }
}

@Suite struct TrailWalkTests {
    private let route = Route(name: "Way", sport: .hiking, points: [
        .init(latitude: 45, longitude: 10, height: 100), .init(latitude: 45.01, longitude: 10, height: 300),
        .init(latitude: 45.02, longitude: 10, height: 200),
    ], waypoints: [.init(name: "Left", latitude: 45.01, longitude: 10, kind: .left),
                   .init(name: "Spring", latitude: 45.01, longitude: 10, kind: .water)])

    @Test func theOtherWayAndBackAgain() {
        #expect(TrailWalk().route(route) == route)
        let reversed = TrailWalk(isReversed: true).route(route)
        #expect(reversed.points.map(\.height) == [200, 300, 100])
        // A turn to the left is one to the right from the other side; water stays where it is.
        #expect(reversed.waypoints.map(\.name) == ["Spring"])
        let both = TrailWalk(isBothWays: true).route(route)
        #expect(both.points.map(\.height) == [100, 300, 200, 300, 100])
        #expect(TrailWalk(isReversed: true, isBothWays: true).route(route).points.map(\.height) == [200, 300, 100, 300, 200])
    }

    @Test func profilesGoTheSameWay() {
        let profile = TrailProfile([.init(at: 0, metres: 100), .init(at: 1000, metres: 300), .init(at: 2000, metres: 200)])
        let both = TrailWalk(isReversed: true, isBothWays: true).profile(profile)
        #expect(both.metres == 4000 && both.up == 300 && both.down == 300)
        #expect(both.heights.map(\.metres) == [200, 300, 100, 300, 200])
    }

    @Test func everyWayHasItsKey() {
        let trail = Trail(id: "a", name: "A", way: [place(0, 0), place(1000, 0)])
        let ways = [false, true].flatMap { r in [false, true].map { TrailWalk(isReversed: r, isBothWays: $0) } }
        #expect(Set(ways.map { $0.key(trail) }).count == 4)
    }

    @Test func aTrailBeginsAtItsLowerEndWhereItCan() {
        func walk(_ start: Double, _ end: Double, canStartAtEnd: Bool = true) -> TrailWalk {
            Trail(id: "a", name: "A", way: [place(0, 0), place(1000, 0)], canStartAtEnd: canStartAtEnd)
                .usualWalk(TrailProfile([.init(at: 0, metres: start), .init(at: 1000, metres: end)]))
        }
        #expect(walk(900, 300).isReversed && !walk(300, 900).isReversed)
        // Nearly level, or no road at the other end: as the engine has it.
        #expect(!walk(310, 300).isReversed && !walk(900, 300, canStartAtEnd: false).isReversed)
    }

    @Test func whatIsNoLoopIsWalkedThereAndBack() {
        func trail(_ metres: Double, isLoop: Bool = false, isOpenEnded: Bool = false) -> Trail {
            Trail(id: "a", name: "A", way: [place(0, 0), place(metres, 0)], isLoop: isLoop, isOpenEnded: isOpenEnded)
        }
        // Down from a ridge road to where no road is: the climb is the way back.
        let down = trail(4500), profile = TrailProfile([.init(at: 0, metres: 900), .init(at: 4500, metres: 200)])
        let walked = down.usualWalk(profile).profile(profile)
        #expect(down.usualWalk(nil) == TrailWalk(isBothWays: true))
        #expect(walked.up == 700 && walked.down == 700 && abs(walked.metres - down.usualMetres) < 5)
        // A loop once, and one way what is too long for a day there and back.
        #expect(trail(4500, isLoop: true).usualWalk(profile) == TrailWalk() && trail(17_000).usualWalk(nil) == TrailWalk())
        #expect(trail(9000, isOpenEnded: true).usualWalk(nil) == TrailWalk())
        #expect(abs(trail(17_000).usualMetres - 17_000) < 20)
    }

    @Test func steepnessIsToldPartByPart() {
        // Flat, then up 200 m in a kilometre, then down 100 m in half a one.
        let profile = TrailProfile([.init(at: 0, metres: 100), .init(at: 1000, metres: 100), .init(at: 2000, metres: 300),
                                    .init(at: 2500, metres: 200), .init(at: 3000, metres: 200)])
        let parts = profile.steepness(parts: 6)
        #expect(parts.map { ($0 * 100).rounded() } == [0, 0, 20, 20, 20, 0])
        #expect(profile.steepness(parts: 1).map { ($0 * 1000).rounded() } == [33])
        #expect(profile.steepness(parts: 0).isEmpty)
    }
}
