import Foundation
import Testing
@testable import Outland
@testable import Trails
import WatchLink

/// From touch to touch in a made-up country. Every segment there is a line of its own, and lines that cross know nothing of
/// each other, as in the real tiles.
@Suite struct WayFinderTests {
    private typealias Spot = (Double, Double)

    private func finder(_ web: PretendMaps) -> (TrailFinder, URL) {
        let folder = URL.temporaryDirectory.appending(path: "ways-\(UUID().uuidString)", directoryHint: .isDirectory)
        return (TrailFinder(keeping: folder, over: web), folder)
    }

    private func leg(_ ways: [MadeUpWay], _ from: Spot, _ to: Spot, walked: [[Spot]] = []) async throws -> Leg {
        let (finder, folder) = finder(country(ways)), (start, end) = (place(from.0, from.1), place(to.0, to.1))
        defer { try? FileManager.default.removeItem(at: folder) }
        let leg = try await finder.way(from: start, to: end, avoiding: walked.map { $0.map { place($0.0, $0.1) } })
        #expect(leg.line.first == start && leg.line.last == end)
        #expect(abs(leg.metres - (leg.line.distances().last ?? 0)) < 0.01)
        return leg
    }

    /// Metres to the east and the north of a place.
    private func spot(_ place: MapPlace) -> Spot { ((place.longitude - 10) * 111_195 * cos(45 * .pi / 180), (place.latitude - 45) * 111_195) }

    /// Whether a leg comes by, within 4 m.
    private func passes(_ leg: Leg, _ spot: Spot) -> Bool {
        leg.line.map(\.point).distance(to: place(spot.0, spot.1).point) * 1.7 < 4
    }

    @Test func followsWaysAcrossTilesAndCrossings() async throws {
        // One trail of 8 km, and one that crosses it where neither has a point.
        let leg = try await leg(trail([(-4000, 0), (4000, 0)]) + trail([(1000, -2000), (1000, 2000)]), (-3500, 0), (1000, 1500))
        #expect(abs(leg.metres - 6000) < 10 && leg.straight.isEmpty && leg.closed == 0 && leg.repeated == 0)
        #expect(passes(leg, (1000, 0)))
    }

    @Test func aBridgeIsNoCrossing() async throws {
        let round: [Spot] = [(1000, 300), (1000, 2000), (3000, 2000), (3000, 0)]
        let leg = try await leg(trail([(-500, 0), (4000, 0)]) + trail(round) + [way("path", [(1000, -300), (1000, 300)], ["brunnel": "bridge"])], (0, 0), (1000, 1500))
        #expect(abs(leg.metres - 7500) < 15 && leg.straight.isEmpty)
    }

    @Test func aForkBesideTheEdgeOfATile() async throws {
        // Two metres before the next tile begins.
        let here = place(0, 0), edge = (here.point.x / OpenMap.edge).rounded(.up) * OpenMap.edge
        let fork = (edge - here.point.x) / here.unitsPerMetre - 2
        let ways = trail([(-3000, 0), (5000, 0)]) + trail([(fork, 1), (fork, 1500)])
        for start in [fork - 1000, fork + 1000] {
            let leg = try await leg(ways, (start, 0), (fork, 1000))
            #expect(abs(leg.metres - 2000) < 10 && leg.straight.isEmpty, "from \(start < fork ? "this" : "that") side")
        }
    }

    @Test func aCornerOfATileCutOff() async throws {
        // It runs through three tiles, but only a metre of it lies in the one in the middle.
        let corner = (place(0, 0).point / OpenMap.edge).rounded(.up) * OpenMap.edge
        for side in [Point(-0.6, -0.6), Point(0.6, 0.6)] {
            let ends = [Point(-400, 400), Point(400, -400)].map { MapPlace(corner + $0 + side) }, spots = ends.map(spot)
            let leg = try await leg(trail(spots), spots[0], spots[1])
            #expect(leg.straight.isEmpty && abs(leg.metres - ends.distances()[1]) < 3)
        }
    }

    @Test func aFewStepsOverTheVerge() async throws {
        let road = way("minor", [(-2000, 0), (2000, 0)])
        let near = try await leg(trail([(0, 30), (0, 2000)]) + [road], (0, 1500), (1000, 0))
        #expect(abs(near.metres - 2500) < 10 && near.straight.count == 1 && abs((near.straight.first?.distances().last ?? 0) - 30) < 4)
        // Nobody knows what is between them: a line, and it says that it is only that.
        let far = try await leg(trail([(0, 150), (0, 2000)]) + [road], (0, 1500), (1000, 0))
        #expect(far.line.count == 2 && far.straight == [far.line])
    }

    @Test func trailsBeforeRoads() async throws {
        let road = way("minor", [(0, 0), (2000, 0)])
        #expect(abs(try await leg(trail([(0, 0), (1000, 1100), (2000, 0)]) + [road], (0, 0), (2000, 0)).metres - 2973) < 10)
        #expect(abs(try await leg(trail([(0, 0), (1000, 2500), (2000, 0)]) + [road], (0, 0), (2000, 0)).metres - 2000) < 10)
        // A highway is no way at all.
        let detour = try await leg([way("trunk", [(0, 0), (2000, 0)]), way("minor", [(0, 0), (0, 3000), (2000, 3000), (2000, 0)])], (0, 0), (2000, 0))
        #expect(abs(detour.metres - 8000) < 15)
    }

    @Test func anotherWayBack() async throws {
        let square: [Spot] = [(0, 0), (1000, 0), (1000, 1000), (0, 1000), (0, 0)], out: [Spot] = [(-800, 0), (0, 0), (1000, 0), (1000, 1000)]
        let back = try await leg(trail([(-800, 0), (0, 0)]) + trail(square), (1000, 1000), (-800, 0), walked: [out])
        #expect(passes(back, (0, 1000)) && !passes(back, (1000, 0)) && abs(back.metres - 2800) < 10)
        // Only the way to the square is walked twice.
        #expect(abs(back.repeated - 800) < 40)
        let only = try await leg(trail([(-800, 0), (3000, 0)]), (3000, 0), (-800, 0), walked: [[(-800, 0), (3000, 0)]])
        #expect(only.straight.isEmpty && abs(only.repeated - only.metres) < 20 && abs(only.metres - 3800) < 10)
    }

    @Test func aroundTheOtherSideOfARing() async throws {
        // The ring is one line in one piece, from the end of the lane around and back to it.
        let home = place(0, 0).point / OpenMap.edge, tile = Tile(z: OpenMap.zoom, x: Int(home.x), y: Int(home.y))
        func at(_ x: Double, _ y: Double) -> MapPlace { MapPlace((Point(Double(tile.x), Double(tile.y)) + Point(x, y) / 4096) * OpenMap.edge) }
        let (finder, folder) = finder(PretendMaps(map: { asked in
            guard asked == tile else { return MadeUpTile().bytes }
            return MadeUpTile().line("transportation", ["class": "path"], [[1000, 1000], [3000, 1000], [3000, 3000], [1000, 3000], [1000, 1000]], [[200, 200], [1000, 1000]]).bytes
        }))
        defer { try? FileManager.default.removeItem(at: folder) }
        let out = [at(200, 200), at(1000, 1000), at(3000, 1000), at(3000, 2000)]
        let short = try await finder.way(from: out[3], to: out[0], avoiding: []), back = try await finder.way(from: out[3], to: out[0], avoiding: [out])
        #expect(passes(short, spot(at(2000, 1000))) && !passes(short, spot(at(1000, 3000))))
        #expect(passes(back, spot(at(1000, 3000))) && !passes(back, spot(at(2000, 1000))) && back.repeated < back.metres / 3)
    }

    @Test func closedWaysAreTheLastChoice() async throws {
        let line: [Spot] = [(0, 0), (2000, 0)], ends = [way("path", [(-500, 0), (0, 0)]), way("path", [(2000, 0), (2500, 0)])]
        let gate = try await leg(ends + [way("track", line, ["access": "no"])], (-500, 0), (2500, 0))
        #expect(gate.straight.isEmpty && abs(gate.closed - 2000) < 10 && abs(gate.metres - 3000) < 10)
        let around = way("path", [(0, 0), (1000, 2000), (2000, 0)])
        #expect(try await leg(ends + [way("track", line, ["access": "no"]), around], (-500, 0), (2500, 0)).closed == 0)
        #expect(try await leg(ends + [way("track", line, ["access": "no", "foot": "designated"])], (-500, 0), (2500, 0)).closed == 0)
        // A private drive leads nowhere, and nor does a path that is not for walkers.
        for no in [way("service", line, ["access": "no"]), way("path", line, ["foot": "no"])] {
            #expect(try await leg(ends + [no], (-500, 0), (2500, 0)).straight.count == 1)
        }
    }

    @Test func besideTheWays() async throws {
        let ways = trail([(-2000, 0), (2000, 0)])
        let aside = try await leg(ways, (-1500, 0), (1000, 100))
        #expect(passes(aside, (1000, 0)) && abs(aside.metres - 2600) < 10 && aside.straight.count == 1)
        let meadow = try await leg(ways, (500, 300), (600, 320))
        #expect(meadow.line.count == 2 && meadow.straight.count == 1)
        #expect(try await leg([], (0, 0), (500, 500)).straight.count == 1)
        // Along a single stretch, in both directions, and nowhere at all.
        #expect(abs(try await leg(ways, (300, 0), (-300, 0)).metres - 600) < 2)
        #expect(try await leg(ways, (300, 0), (300, 0)).metres == 0)
    }

    @Test func aTouchMeansATrail() async throws {
        let (finder, folder) = finder(country(trail([(-1000, 0), (1000, 0)]) + [way("minor", [(-1000, 25), (1000, 25)]), way("path", [(320, 0), (320, -900)])]))
        defer { try? FileManager.default.removeItem(at: folder) }
        func snapped(_ east: Double, _ north: Double, _ reach: Double) async throws -> Spot? {
            try await finder.nearestWay(to: place(east, north), within: reach).map(spot)
        }
        let trail = try #require(try await snapped(-500, 14, 40)), road = try #require(try await snapped(-500, 22, 40)), fork = try #require(try await snapped(310, 4, 40))
        #expect(abs(trail.0 + 500) < 2 && abs(trail.1) < 2, "the trail, though the road is nearer")
        #expect(abs(road.1 - 25) < 2)
        #expect(abs(fork.0 - 320) < 2 && abs(fork.1) < 2)
        #expect(try await snapped(-500, -200, 60) == nil)
    }

    @Test func saysWhyThereIsNoWay() async throws {
        let web = country(trail([(-3000, 0), (3000, 0)])), (finder, folder) = finder(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        await #expect(throws: AreaError.tooLarge) { try await finder.way(from: place(0, 0), to: place(26_000, 0), avoiding: []) }
        let known = try await finder.way(from: place(-1000, 0), to: place(1000, 0), avoiding: [])
        web.trouble.withLock { $0 = { _ in throw URLError(.notConnectedToInternet) } }
        #expect(try await finder.way(from: place(-1000, 0), to: place(1000, 0), avoiding: []) == known)
        await #expect(throws: AreaError.unreachable) { try await finder.nearestWay(to: place(40_000, 0), within: 30) }
        await #expect(throws: AreaError.unreachable) { try await finder.way(from: place(40_000, 0), to: place(41_000, 0), avoiding: []) }
    }

    @Test func anIslandIsKnownAtOnce() async throws {
        let web = country(trail([(-30_000, 0), (30_000, 0)]) + trail([(-2000, -30_000), (-2000, 30_000)]) + trail([(0, 700), (300, 700)]))
        let (finder, folder) = finder(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        let leg = try await finder.way(from: place(-1500, 0), to: place(150, 700), avoiding: [])
        #expect(leg.line.count == 2 && leg.straight == [leg.line])
        #expect(web.asked.withLock { $0.filter { $0.contains("/14/") }.count } <= 12, "nobody needs the country around it")
    }

    @Test func aHoleInTheMap() async throws {
        let ways = trail([(-3000, 0), (3000, 0)]) + trail([(-3000, 0), (-3000, 4000), (3000, 4000), (3000, 0)])
        /// The way when the tile with a spot cannot be had.
        func leg(without spot: Spot) async throws -> Leg {
            let web = country(ways), (finder, folder) = finder(web), tile = place(spot.0, spot.1).point / OpenMap.edge
            defer { try? FileManager.default.removeItem(at: folder) }
            let missing = "/14/\(Int(tile.x))/\(Int(tile.y))."
            web.trouble.withLock { $0 = { address in if address.contains(missing) { throw URLError(.timedOut) } } }
            return try await finder.way(from: place(-2900, 0), to: place(2900, 0), avoiding: [])
        }
        // Around it is no answer; far away it does not matter.
        await #expect(throws: AreaError.unreachable) { try await leg(without: (0, 0)) }
        #expect(abs(try await leg(without: (0, 4000)).metres - 5800) < 10)
    }

    @Test func stopsWhenAskedTo() async throws {
        let web = country(trail([(-20_000, 0), (20_000, 0)])), (finder, folder) = finder(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        web.trouble.withLock { $0 = { _ in try await Task.sleep(for: .milliseconds(30)) } }
        let task = Task { try await finder.way(from: place(-9000, 0), to: place(9000, 0), avoiding: []) }
        while web.asked.withLock({ $0.count }) < 3 { try await Task.sleep(for: .milliseconds(2)) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func whereTheDateChanges() async throws {
        let web = country([]), (finder, folder) = finder(web), last = MapPlace(latitude: 45, longitude: 180)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try await finder.nearestWay(to: last, within: 60) == nil)
        #expect(try await finder.way(from: last, to: MapPlace(latitude: 45, longitude: 179.99), avoiding: []).straight.count == 1)
        #expect(web.asked.withLock { !$0.contains { $0.contains("/16384/") } })
    }

    @Test func aDrawnRouteHasTheHeightsOfATrail() async throws {
        let web = country(trail([(-1500, 0), (1500, 0)])) { $0.x.truncatingRemainder(dividingBy: 1) * 100 }, (finder, folder) = finder(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        var trails: [Trail] = []
        for try await search in finder.trails(in: TrailRegion(around: place(0, 0), metres: 1000)) { trails = search.trails }
        let trail = try #require(trails.first)
        #expect(try await finder.route(along: trail.way, name: trail.name) == finder.route(of: trail))
    }

    @Test func aCityIsCrossedInNoTime() async throws {
        // Sixty streets with nine hundred crossings.
        let streets = (0..<30).flatMap { at in
            [way("minor", [(Double(at) * 100, 0), (Double(at) * 100, 2900)]), way("minor", [(0, Double(at) * 100), (2900, Double(at) * 100)])]
        }
        let start = ContinuousClock.now, leg = try await leg(streets, (0, 0), (2900, 2900))
        #expect(abs(leg.metres - 5800) < 20 && leg.straight.isEmpty)
        #expect(start.duration(to: .now) < .seconds(20), "in a debug build")
    }

    @Test func theCheapestComesFirst() {
        var heap = Cheapest<Int>(), dice = SystemRandomNumberGenerator(), out: [Int] = []
        let numbers = (0..<500).map { _ in Int.random(in: 0..<100, using: &dice) }
        for number in numbers { heap.add(number, Double(number)) }
        #expect(heap.least == numbers.min().map(Double.init))
        while let next = heap.next() { out.append(next) }
        #expect(out == numbers.sorted() && heap.least == nil)
    }
}
