import Foundation
import Synchronization
import Testing
@testable import Outland
@testable import Trails
import WatchLink

/// Metres to the east and the north of a place in the middle of nowhere.
func place(_ east: Double, _ north: Double, at longitude: Double = 10) -> MapPlace {
    MapPlace(latitude: 45 + north / 111_195, longitude: longitude + east / 111_195 / cos(45 * .pi / 180))
}

/// The same country in the middle of the United States, where there are official trails, too.
private let america = -100.0

@Suite struct TrailTests {
    @Test func aLongLineIsThinnedForTheMapAndKeptWhole() {
        let way = (0...4000).map { place(Double($0) * 10, 300 * sin(Double($0) / 40)) }
        let trail = Trail(id: "a", name: "Wavy", way: way)
        #expect(trail.line.count == 80)
        #expect(trail.line.first == way.first && trail.line.last == way.last && trail.start == way[0])
        #expect(trail.way == way)
        #expect(trail.metres > 40_000 && trail.metres < 60_000)
        #expect(abs(trail.box.middle.latitude - 45) < 0.001)
    }

    @Test func aLoopKeepsItsShape() {
        let way = (0...360).map { place(500 * cos(Double($0) * .pi / 180), 500 * sin(Double($0) * .pi / 180)) }
        let trail = Trail(id: "a", name: "Round", way: way, isLoop: true)
        #expect(trail.line.count > 20 && abs(trail.line.distances().last! - trail.metres) < 20)
    }

    @Test func twoPointsAreATrail() {
        let trail = Trail(id: "a", name: "Short", way: [place(0, 0), place(100, 0)])
        #expect(trail.line.count == 2 && abs(trail.metres - 100) < 0.5)
    }

    @Test func aRegionReachesAsFarAsAsked() {
        let region = TrailRegion(around: place(0, 0), metres: 10_000)
        let corner = [MapPlace(latitude: region.south, longitude: region.west), MapPlace(latitude: region.south, longitude: region.east)]
        #expect(abs((corner.distances().last ?? 0) - 20_000) < 60)
        let north = TrailRegion(around: MapPlace(latitude: 84.99, longitude: 179.9))
        #expect(north.north == 85 && north.east == 180)
    }
}

@Suite struct TrailProfileTests {
    private func profile(_ heights: Double..., every step: Double = 100) -> TrailProfile {
        TrailProfile(heights.enumerated().map { .init(at: Double($0.offset) * step, metres: $0.element) })
    }

    @Test func bumpsDoNotCount() {
        let flat = profile(100, 102, 100, 101.9, 99.5, 102)
        #expect(flat.up == 0 && flat.down == 0 && flat.highest == 102 && flat.lowest == 99.5)
    }

    @Test func hillsCountFromFootToTop() {
        // Bumps of 2 m on the way change nothing.
        let hill = profile(100, 130, 128, 180, 178, 200, 199, 150, 151, 100)
        #expect(hill.up == 100 && hill.down == 100)
        #expect(hill.highest == 200 && hill.lowest == 100)
        let valley = profile(200, 100, 140)
        #expect(valley.up == 40 && valley.down == 100)
    }

    @Test func theOtherWayAndBothWays() {
        let way = profile(100, 200, 150, every: 1000)
        let back = way.reversed(), both = way.thereAndBack()
        #expect(back.up == way.down && back.down == way.up && back.heights.map(\.at) == [0, 1000, 2000])
        #expect(both.metres == 4000 && both.up == 150 && both.down == 150)
        #expect(both.heights.map(\.metres) == [100, 200, 150, 200, 100])
    }

    @Test func signpostTimeAndGrade() {
        // 8 km flat: 2 h. 600 m up and down again over 10 km: 3.2 h for the height, half of 2.5 h for the way.
        #expect(abs(profile(0, 0, every: 8000).seconds - 7200) < 1)
        let climb = profile(400, 1000, 400, every: 5000)
        #expect(abs(climb.seconds / 3600 - (3.2 + 1.25)) < 0.01)
        #expect(climb.grade == .hard)
        #expect(profile(0, 1000, every: 14_000).grade == .veryHard)
        #expect(profile(0, 30, every: 3000).grade == .easy)
        #expect(profile(0, 200, every: 5000).grade == .moderate)
        #expect(profile(0, 450, every: 6000).grade == .moderate)
        #expect(profile(0, 700, every: 9000).grade == .hard)
    }
}

/// Joining pieces, in units of the closest zoom level.
@Suite struct TrailNetTests {
    /// A wavy line, so that no two places look alike.
    private func line(_ from: Point, _ to: Point) -> [Point] {
        (0...20).map { step in
            let share = Double(step) / 20, along = to - from, wave = sin(share * .pi * 4) * 0.02
            return from + along * share + Point(-along.y, along.x) * wave
        }
    }

    private func ring(_ middle: Point, _ radius: Double, from: Double = 0, to: Double = 360) -> [Point] {
        stride(from: from, through: to, by: 5).map { middle + Point(cos($0 * .pi / 180), sin($0 * .pi / 180)) * radius }
    }

    private func only(_ lines: [[Point]], likesLoops: Bool = false) throws -> TrailNet.Walk {
        let walks = TrailNet(lines).walks(likesLoops: likesLoops)
        #expect(walks.count == 1)
        return try #require(walks.first)
    }

    @Test func piecesInAnyOrderAndDirectionAreOneLine() throws {
        let whole = line([0, 0], [2000, 700]), pieces = [Array(whole[12...]), Array(whole[0...5].reversed()), Array(whole[5...12])]
        let walk = try only(pieces + [pieces[1]])
        #expect(abs(walk.line.length - whole.length) < 1 && !walk.isLoop && walk.ends.count == 2)
        #expect(walk.line.first == whole.first && walk.line.last == whole.last || walk.line.first == whole.last && walk.line.last == whole.first)
    }

    @Test func aSpurIsLeftOut() throws {
        // It ends in the middle of the other line, where the tiles have no point.
        let walk = try only([[[0, 0], [2000, 0]], [[700, 0.9], [700, 300]]])
        #expect(abs(walk.line.length - 2000) < 1 && walk.ends.count == 3)
        // The longer way wins, not the straighter one.
        let long = try only([[[0, 0], [2000, 0]], [[700, 0.9], [700, 1500]]])
        #expect(abs(long.line.length - 2800) < 2)
    }

    @Test func aRingIsALoop() throws {
        let walk = try only([ring([0, 0], 300, to: 100), ring([0, 0], 300, from: 100)])
        #expect(walk.isLoop && walk.line.first == walk.line.last && walk.ends.isEmpty)
        #expect(abs(walk.line.length - 2 * .pi * 300) < 5)
    }

    @Test func outToTheRingAroundAndBack() throws {
        let stem: [[Point]] = [[[300, 0], [700, 0]]]
        let walk = try only(stem + [ring([0, 0], 300)])
        #expect(walk.isLoop && walk.line.first == [700, 0] && walk.line.last == [700, 0])
        #expect(abs(walk.line.length - (800 + 2 * .pi * 300)) < 5)
        // On at the other side as well: a way through, by the shorter half.
        let through = try only(stem + [ring([0, 0], 300), [[-300, 0], [-1500, 0]]])
        #expect(!through.isLoop && abs(through.line.length - (400 + .pi * 300 + 1200)) < 5)
        // A long trail with a small ring at its end is a trail.
        let long = try only([[[300, 0], [9000, 0]], ring([0, 0], 300)])
        #expect(!long.isLoop)
        #expect(try only([[[300, 0], [5000, 0]], ring([0, 0], 300)], likesLoops: true).isLoop)
    }

    @Test func aShortCutDoesNotShortenALoop() throws {
        let walk = try only([ring([0, 0], 300), [[0, 300], [0, -300]]])
        #expect(walk.isLoop && abs(walk.line.length - 2 * .pi * 300) < 5)
    }

    @Test func aRoadInBetweenIsCrossed() throws {
        let walk = try only([[[0, 0], [1000, 0]], [[1020, 10], [2000, 0]]])
        #expect(abs(walk.line.length - 2002.5) < 1)
        #expect(TrailNet([[[0, 0], [1000, 0]], [[1200, 0], [2000, 0]]]).walks(likesLoops: false).count == 2)
        // A ring that is open by a few metres is closed, a short piece is not bent into one.
        #expect(try only([ring([0, 0], 300, to: 355)]).isLoop)
        #expect(try !only([[[0, 0], [30, 30], [20, 0]]]).isLoop)
    }

    @Test func survivesATangle() {
        var lines: [[Point]] = []
        for index in 0..<30 {
            lines.append([Point(Double(index) * 40, 0), Point(Double(index) * 40, 1160)])
            lines.append([Point(0, Double(index) * 40), Point(1160, Double(index) * 40)])
        }
        let start = ContinuousClock.now
        #expect(TrailNet(lines).walks(likesLoops: true).count == 1)
        #expect(start.duration(to: .now) < .seconds(20), "nine hundred crossings, in a debug build")
    }
}

/// Searching a made-up country around 45 north, 10 east.
@Suite struct TrailFinderTests {
    private struct Way {
        var values: [String: String]
        /// Metres to the east and the north.
        var line: [(Double, Double)]
        var layer = "transportation_name"
    }

    private func path(_ name: String, _ line: [(Double, Double)], _ more: [String: String] = [:]) -> Way {
        Way(values: ["class": "path", "subclass": "path", "name": name].merging(more) { $1 }, line: line)
    }

    /// A way without a name.
    private func way(_ kind: String, _ line: [(Double, Double)]) -> Way { Way(values: ["class": kind], line: line, layer: "transportation") }

    /// Every tile shows whole lines, as far as they touch it; the finder has to cut them.
    private func country(_ ways: [Way], parking: (Double, Double)? = nil, height: (@Sendable (Point) -> Double)? = nil,
                         at longitude: Double = 10, official: [Agency] = [], page: Int = 2000) -> PretendMaps {
        let lines = ways.map { way in (way.values, way.line.map { place($0.0, $0.1, at: longitude).point / OpenMap.edge }, way.layer) }
        let parking = parking.map { place($0.0, $0.1, at: longitude).point / OpenMap.edge }
        return PretendMaps(map: { tile in
            let corner = Point(Double(tile.x), Double(tile.y))
            var empty = MadeUpTile().place("place", ["class": "hamlet", "name": "Nowhere"], [2100, 2000])
            if let parking, all(parking .>= corner), all(parking .< corner + 1) {
                let at = (parking - corner) * 4096
                empty = empty.place("poi", ["class": "parking"], [Int(at.x), Int(at.y)])
            }
            return lines.reduce(empty) { made, way in
                let parts = zip(way.1, way.1.dropFirst()).filter { from, to in
                    all(pointwiseMax(from, to) .>= corner - 0.02) && all(pointwiseMin(from, to) .<= corner + 1.02)
                }
                return parts.reduce(made) { made, part in
                    // Within what a tile may hold, whatever the length of the segment.
                    let pieces = cut([part.0, part.1], into: Rectangle(z: 14, x: tile.x - 1, y: tile.y - 1, width: 3, height: 3), edge: 1)
                    return pieces.reduce(made) { made, piece in
                        let own = Point(Double(tile.x - 1 + piece.tile % 3), Double(tile.y - 1 + piece.tile / 3)) - corner
                        return piece.pieces.reduce(made) { made, line in
                            made.line(way.2, way.0, line.map {
                                let at = (($0 + own) * 4096).rounded(.toNearestOrAwayFromZero)
                                return [Int(at.x), Int(at.y)]
                            })
                        }
                    }
                }
            }.bytes
        }, height: height, official: Self.service(official, page: page))
    }

    /// A trail as an agency has it, in metres to the east and the north of the made-up country in America.
    private struct Agency {
        var name: String
        var by = "U.S. Forest Service"
        var line: [(Double, Double)]
    }

    /// The service of the official trails: what touches the asked square, some at a time.
    private static func service(_ trails: [Agency], page: Int) -> @Sendable (URL) -> Data {
        let lines = trails.map { trail in trail.line.map { place($0.0, $0.1, at: america) } }
        return { url in
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func value(_ name: String) -> String { items.first { $0.name == name }?.value ?? "" }
            let box = value("geometry").split(separator: ",").compactMap { Double($0) }, skip = Int(value("resultOffset")) ?? 0
            let touching = trails.indices.filter { index in
                zip(lines[index], lines[index].dropFirst()).contains { from, to in
                    (0...200).contains { step in
                        let share = Double(step) / 200
                        let east = from.longitude + (to.longitude - from.longitude) * share, north = from.latitude + (to.latitude - from.latitude) * share
                        return box.count == 4 && east >= box[0] && north >= box[1] && east <= box[2] && north <= box[3]
                    }
                }
            }
            let features: [[String: Any]] = touching.dropFirst(skip).prefix(page).map { index in
                ["attributes": ["objectid": index, "name": trails[index].name, "sourceoriginator": trails[index].by, "routetype": "Trail"],
                 "geometry": ["paths": [lines[index].map { [$0.longitude, $0.latitude] }]]]
            }
            let answer: [String: Any] = ["features": features, "exceededTransferLimit": touching.count > skip + page]
            return (try? JSONSerialization.data(withJSONObject: answer)) ?? Data()
        }
    }

    private func finder(_ web: PretendMaps, patience: Duration = .seconds(8)) -> (TrailFinder, URL) {
        let folder = URL.temporaryDirectory.appending(path: "trails-\(UUID().uuidString)", directoryHint: .isDirectory)
        return (TrailFinder(keeping: folder, over: web, patience: patience), folder)
    }

    private func asksTheAgencies(_ address: String) -> Bool { address.contains("nationalmap") }

    @Test func addsTheOfficialTrailsThatTheMapLacks() async throws {
        let web = country([path("Elk Trail", [(-2000, 0), (2000, 0)]), way("path", [(-2000, 1000), (2000, 1000)])], at: america, official: [
            // Two pieces of one, and nothing of it on the map. One a piece and an answer at a time.
            Agency(name: "MILL CK TR #12", line: [(-1500, -1500), (0, -1500)]),
            Agency(name: "MILL CK TR #12", line: [(0, -1500), (1500, -1500)]),
            // The map has it as a path without a name.
            Agency(name: "SMITH MTN TR", by: "New York Department of Environmental Conservation", line: [(-1800, 1000), (1800, 1000)]),
            // The map has these: under another name, and under its name a little to the side.
            Agency(name: "BARTON TRAIL", line: [(-1500, 10), (1500, 10)]),
            Agency(name: "ELK TR #4", line: [(-1500, -100), (1500, -100)]),
            // Too short, and nameless.
            Agency(name: "BENCH TRAIL", line: [(-200, 1600), (100, 1600)]),
            Agency(name: "TRAIL 12", line: [(-1500, -600), (1500, -600)]),
        ], page: 1)
        let (finder, folder) = finder(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        let trails = try await search(finder, TrailRegion(around: place(0, 0, at: america), metres: 2500))
        #expect(trails.map(\.name) == ["Elk Trail", "Mill Creek Trail", "Smith Mountain Trail"])
        #expect(trails.map(\.publisher) == [nil, "U.S. Forest Service", "State of New York"])
        #expect(abs((trails.dropFirst().first?.metres ?? 0) - 3000) < 15)
        #expect(Set(trails.map(\.id)).count == 3)
        #expect(web.open.withLock { $0.most } <= 4)
    }

    @Test func anOfficialTrailIsTheSameFromEverywhere() async throws {
        // Longer than a square of the service is wide.
        let web = country([], at: america, official: [
            Agency(name: "LONG WAY", line: [(-30_000, 0), (0, 0)]), Agency(name: "LONG WAY", line: [(0, 0), (30_000, 100)]),
        ])
        let (finder, folder) = finder(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        let here = try await search(finder, TrailRegion(around: place(10_000, 0, at: america), metres: 12_000))
        let there = try await search(finder, TrailRegion(around: place(-12_000, 0, at: america), metres: 12_000))
        let trail = try #require(here.first)
        #expect(here == there && here.count == 1 && !trail.isOpenEnded && abs(trail.metres - 60_000) < 100)
        // Kept answers serve without a network.
        web.trouble.withLock { $0 = { _ in throw URLError(.notConnectedToInternet) } }
        #expect(try await search(finder, TrailRegion(around: place(10_000, 0, at: america), metres: 12_000)) == here)
    }

    @Test(arguments: ["failing", "slow", "garbled"])
    func aSearchDoesNotDependOnTheAgencies(how: String) async throws {
        let ways = [path("Elk Trail", [(-2000, 0), (2000, 0)])], agency = Agency(name: "MILL CK TR", line: [(-1500, -1500), (1500, -1500)])
        let web = country(ways, at: america, official: how == "garbled" ? [] : [agency])
        // What the service says when something is wrong is no list of trails.
        let garbled = PretendMaps(map: { _ in MadeUpTile().bytes }, official: { _ in Data(#"{"error":{"code":400}}"#.utf8) })
        web.trouble.withLock { $0 = { address in
            guard address.contains("nationalmap") else { return }
            if how == "failing" { throw URLError(.badServerResponse) }
            if how == "slow" { try await Task.sleep(for: .seconds(60)) }
        } }
        let (finder, folder) = finder(how == "garbled" ? garbled : web, patience: .milliseconds(how == "slow" ? 500 : 8000))
        defer { try? FileManager.default.removeItem(at: folder) }
        let start = ContinuousClock.now
        let trails = try await search(finder, TrailRegion(around: place(0, 0, at: america), metres: 2500))
        #expect(trails.map(\.name) == (how == "garbled" ? [] : ["Elk Trail"]))
        #expect(start.duration(to: .now) < .seconds(30))
        // Nothing of it was kept: the next search asks again.
        let asked = (how == "garbled" ? garbled : web).asked.withLock { $0.filter(asksTheAgencies).count }
        web.trouble.withLock { $0 = { _ in } }
        let again = try await search(finder, TrailRegion(around: place(0, 0, at: america), metres: 2500))
        #expect((how == "garbled" ? garbled : web).asked.withLock { $0.filter(asksTheAgencies).count } > asked)
        if how != "garbled" { #expect(again.map(\.name) == ["Elk Trail", "Mill Creek Trail"]) }
    }

    @Test func onlyTheUnitedStatesAreAskedFor() async throws {
        let web = country([path("Elk Trail", [(-2000, 0), (2000, 0)])])
        let (finder, folder) = finder(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try await search(finder, TrailRegion(around: place(0, 0), metres: 2500))
        #expect(web.asked.withLock { !$0.isEmpty && !$0.contains(where: asksTheAgencies) })
    }

    @Test func stoppingStopsTheAgencies() async throws {
        let web = country([], at: america), (finder, folder) = finder(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        let stopped = Mutex(false)
        web.trouble.withLock { $0 = { address in
            guard address.contains("nationalmap") else { return }
            do { try await Task.sleep(for: .seconds(60)) } catch {
                stopped.withLock { $0 = true }
                throw error
            }
        } }
        let task = Task { for try await _ in finder.trails(in: TrailRegion(around: place(0, 0, at: america), metres: 2000)) {} }
        while web.asked.withLock({ !$0.contains(where: asksTheAgencies) }) { try await Task.sleep(for: .milliseconds(2)) }
        task.cancel()
        try? await task.value
        let start = ContinuousClock.now
        while !stopped.withLock({ $0 }), start.duration(to: .now) < .seconds(5) { try await Task.sleep(for: .milliseconds(5)) }
        #expect(stopped.withLock { $0 })
    }

    @Test(arguments: [
        ("SMITH MTN TR", "Smith Mountain Trail"), ("BEAR CK LOOP TRL #112", "Bear Creek Loop Trail"), ("MILL RD - ELK TR", "Elk Trail"),
        ("MT CRAG - O'NEAL BR", "Mount Crag - O'Neal Branch"), ("MCCABE OVERLOOK AT THE FALLS", "McCabe Overlook at the Falls"),
        ("#67 Birch Hollow Access", "Birch Hollow Access"), ("Sam's Ridge Greenway Phase 2", "Sam's Ridge Greenway"), ("CCC", "CCC"),
        ("Conn Trail", "Conn Trail"), ("LOOP CONN", "Loop Connector"),
        ("UNKNOWN", nil), ("TR38", nil), ("TRAIL 12", nil), ("151", nil), ("Fern River Blueway", nil), ("RIDGE SNOWMOBILE TRAIL", nil),
    ])
    func namesReadLikeASign(given: String, name: String?) {
        #expect(OfficialTrails.name(given) == name)
    }

    @Test(arguments: [
        ("US Forest Service", "U.S. Forest Service"), ("National Park Service", "National Park Service"),
        ("Utah Automated Geographic Reference Center (AGRC)", "State of Utah"), ("State of Tennessee", "State of Tennessee"),
        ("West Virginia GIS Technical Center", "State of West Virginia"), ("Ohio Valley Trail Association", "Ohio Valley Trail Association"),
        ("PINE COUNTY PARKS", "Pine County Parks"),
    ])
    func saysWhoPublishes(given: String, publisher: String) {
        #expect(OfficialTrails.publisher(given) == publisher)
    }

    private func search(_ finder: TrailFinder, _ region: TrailRegion) async throws -> [Trail] {
        var last: TrailSearch?, share = 0.0
        for try await search in finder.trails(in: region) {
            #expect(search.share >= share && last?.isDone != true)
            (last, share) = (search, search.share)
        }
        #expect(last?.isDone == true && share == 1)
        return last?.trails.sorted { $0.name < $1.name } ?? []
    }

    @Test func findsTrailsAndFollowsThemToTheirEnds() async throws {
        let web = country([
            path("Old  Mill Trail", [(-9000, 100), (-3000, 400)]), path("Old Mill Trail", [(-3000, 400), (0, 0), (8000, -500)]),
            path("Way to the bench", [(100, 100), (300, 100)]), path("Golf course path", [(0, 900), (3000, 900)]),
            Way(values: ["class": "track", "name": "Forest Road 7"], line: [(-1000, 2000), (1500, 2000)]),
            path("Lake Loop", [(500, 500), (1500, 500), (1500, 1500), (500, 1500), (500, 500)], ["route_1_network": "lwn", "route_1_name": "Lake Loop"]),
            Way(values: ["class": "minor", "name": "Main Street", "route_1_network": "rwn", "route_1_name": "Ridge Way"], line: [(-2000, -900), (2000, -900)]),
            Way(values: ["class": "minor", "name": "Side Street", "route_1_network": "us-state"], line: [(-2000, -1200), (2000, -1200)]),
        ])
        let (finder, folder) = finder(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        let trails = try await search(finder, TrailRegion(around: place(0, 0), metres: 2500))
        #expect(trails.map(\.name) == ["Forest Road 7", "Lake Loop", "Old Mill Trail", "Ridge Way"])
        #expect(trails.map(\.kind) == [.track, .signed, .path, .signed])
        #expect(trails.map(\.isLoop) == [false, true, false, false])
        #expect(trails.allSatisfy { !$0.isOpenEnded })
        let lengths: [Double] = [2500, 4000, 6007 + 3027 + 8016, 4000]
        for (trail, metres) in zip(trails, lengths) { #expect(abs(trail.metres - metres) < 15, "\(trail.name)") }
        #expect(web.open.withLock { $0.most } <= 4)
    }

    @Test func aRoadClosesTheGap() async throws {
        // The trail follows a road for half a kilometre. A shorter way is a motorway, and nobody walks there.
        let trail = [path("Two Parts", [(-3000, 0), (-250, 0)]), path("Two Parts", [(250, 0), (3000, 0)])]
        let road = way("minor", [(-900, -300), (-250, 0), (-200, 150), (200, 150), (250, 0), (900, -300)])
        let (one, folder) = finder(country(trail + [road, way("motorway", [(-250, 0), (250, 0)])]))
        defer { try? FileManager.default.removeItem(at: folder) }
        let found = try await search(one, TrailRegion(around: place(0, 0), metres: 2000))
        #expect(found.count == 1 && abs((found.first?.metres ?? 0) - (5500 + 2 * 158.1 + 400)) < 15)
        // Only by a long detour, or not at all: they stay two.
        for detour in [[way("track", [(-250, 0), (-250, 900), (250, 900), (250, 0)])], []] {
            let (other, folder) = finder(country(trail + detour))
            defer { try? FileManager.default.removeItem(at: folder) }
            let found = try await search(other, TrailRegion(around: place(0, 0), metres: 2000))
            #expect(found.count == 2 && Set(found.map(\.id)).count == 2)
        }
    }

    @Test func beginsWhereOneArrives() async throws {
        let trail = path("Up the Hill", [(-2000, 0), (2000, 0)]), region = TrailRegion(around: place(0, 0), metres: 1500)
        /// How far to the east it starts, to 10 m, and whether it could start at its end.
        func start(_ ways: [Way], parking: (Double, Double)? = nil) async throws -> [Int] {
            let (finder, folder) = finder(country(ways, parking: parking))
            defer { try? FileManager.default.removeItem(at: folder) }
            let first = try #require(try await search(finder, region).first)
            let east = [place(0, 0), MapPlace(latitude: 45, longitude: first.start.longitude)].distances()[1] * (first.start.longitude < 10 ? -1 : 1)
            return [Int((east / 10).rounded()) * 10, first.canStartAtEnd ? 1 : 0]
        }
        let west = way("minor", [(-2100, -500), (-2100, 500)]), east = way("minor", [(2050, -500), (2050, 500)])
        // From the west unless something speaks against it.
        #expect(try await start([trail]) == [-2000, 1])
        #expect(try await start([trail, east]) == [2000, 0])
        #expect(try await start([trail, west, east]) == [2000, 1])
        #expect(try await start([trail, west], parking: (2090, 10)) == [2000, 1])
        let ring = path("Round the Lake", [(0, 900), (900, 0), (0, -900), (-900, 0), (0, 900)])
        #expect(try await start([ring], parking: (930, 0)) == [900, 0])
        #expect(try await start([trail, west, way("trunk", [(2050, -500), (2050, 500)])]) == [2000, 1])
        // A dirt road begins at the paved one.
        #expect(try await start([Way(values: ["class": "track", "name": "Mill Road"], line: trail.line), east]) == [2000, 0])
    }

    @Test func aTrailIsTheSameFromEverywhere() async throws {
        let web = country([path("Long Way", [(-6000, 0), (0, 300), (6000, 0)]), path("Brook Trail", [(-500, -500), (900, -700)])])
        let (finder, folder) = finder(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        let here = try await search(finder, TrailRegion(around: place(0, 0), metres: 2000)), asked = web.asked.withLock { $0.count }
        let there = try await search(finder, TrailRegion(around: place(-3000, 0), metres: 2500))
        // Somebody's library knows it by this: it must never change.
        #expect(here.map(\.id) == ["brooktrail@2249,500", "longway@2250,499"])
        #expect(there == here.filter { found in there.contains { $0.id == found.id } } && there.contains { $0.name == "Long Way" })
        // Looked at again without a network, it is still there.
        web.trouble.withLock { $0 = { _ in throw URLError(.notConnectedToInternet) } }
        #expect(try await search(finder, TrailRegion(around: place(0, 0), metres: 2000)) == here)
        #expect(asked > 0)
    }

    @Test func oneTrailWithTwoNamesIsOne() async throws {
        let line = [(-1500.0, 0.0), (0.0, 200.0), (1500.0, 0.0)]
        let (finder, folder) = finder(country([
            path("Sam's Ridge Trail", line, ["route_1_network": "lwn", "route_1_name": "Sams Ridge Trail"]),
            Way(values: ["class": "track", "name": "Mill Fire Road", "route_1_network": "rwn", "route_1_name": "Mill Road"], line: line.map { ($0.0, $0.1 - 900) }),
            Way(values: ["class": "track", "name": "White Oak Road", "route_1_network": "lwn", "route_1_name": "Whiteoak Road"], line: line.map { ($0.0, $0.1 + 900) }),
            // Next to each other, but two; and two routes on one path.
            path("Mill Trail", line.map { ($0.0, $0.1 - 1000) }), path("Other Way", line.map { ($0.0, $0.1 + 500) }, ["route_1_network": "lwn", "route_1_name": "High Route"]),
        ]))
        defer { try? FileManager.default.removeItem(at: folder) }
        let trails = try await search(finder, TrailRegion(around: place(0, 0), metres: 2000))
        #expect(trails.map(\.name) == ["High Route", "Mill Road", "Mill Trail", "Other Way", "Sam's Ridge Trail", "White Oak Road"])
        #expect(trails.map(\.kind) == [.signed, .signed, .path, .path, .signed, .signed])
    }

    @Test func aVeryLongTrailIsNotFollowedToItsEnd() async throws {
        let (finder, folder) = finder(country([path("Great Divide", [(-200_000, 0), (200_000, 0)])]))
        defer { try? FileManager.default.removeItem(at: folder) }
        let trail = try #require(try await search(finder, TrailRegion(around: place(0, 0), metres: 2000)).first)
        #expect(trail.isOpenEnded && trail.metres > 60_000 && trail.metres < 80_000)
    }

    @Test func saysWhyThereIsNothing() async throws {
        let web = country([]), (finder, folder) = finder(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try await search(finder, TrailRegion(around: place(0, 0), metres: 2000)).isEmpty)
        await #expect(throws: AreaError.tooLarge) { try await search(finder, TrailRegion(around: place(0, 0), metres: 60_000)) }
        web.trouble.withLock { $0 = { _ in throw URLError(.notConnectedToInternet) } }
        await #expect(throws: AreaError.unreachable) { try await search(finder, TrailRegion(around: place(50_000, 0), metres: 2000)) }
    }

    @Test func stopsWhenNobodyListens() async throws {
        let web = country([path("Old Trail", [(-9000, 0), (9000, 0)])]), (finder, folder) = finder(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        web.trouble.withLock { $0 = { address in if address.contains("/14/") { try await Task.sleep(for: .milliseconds(20)) } } }
        let task = Task { for try await _ in finder.trails(in: TrailRegion(around: place(0, 0), metres: 12_000)) {} }
        while web.asked.withLock({ $0.count }) < 6 { try await Task.sleep(for: .milliseconds(2)) }
        task.cancel()
        try? await task.value
        let asked = web.asked.withLock { $0.count }
        try await Task.sleep(for: .milliseconds(300))
        #expect(web.asked.withLock { $0.count } <= asked + 6, "only what was on its way")
    }

    @Test func knowsTheHeights() async throws {
        // A ridge from south to north, 500 m high, that the trail crosses: 100 m at 5 km from it on either side.
        let ridge = place(0, 0).point.x / (OpenMap.edge * 2), wide = place(5000, 0).point.x / (OpenMap.edge * 2) - ridge
        let web = country([path("Over the Top", [(-5000, 0), (2500, 0)])]) { 100 + 400 * max(0, 1 - abs($0.x - ridge) / wide) }
        let (finder, folder) = finder(web)
        defer { try? FileManager.default.removeItem(at: folder) }
        let trail = try #require(try await search(finder, TrailRegion(around: place(0, 0), metres: 2000)).first)
        let profile = try await finder.profile(of: trail), up = max(profile.up, profile.down), down = min(profile.up, profile.down)
        #expect(abs(up - 400) < 8 && abs(down - 200) < 8 && abs(profile.highest - 500) < 5 && abs(profile.lowest - 100) < 5)
        #expect(abs(profile.metres - trail.metres) < 1 && profile.heights.count > 400)
        let asked = web.asked.withLock { $0.count }
        #expect(try await finder.profile(of: trail) == profile && web.asked.withLock { $0.count } == asked)
        let route = try await finder.route(of: trail)
        #expect(route.name == "Over the Top" && route.sport == .hiking && route.points.allSatisfy { $0.height != nil })
        #expect(abs((route.distances().last ?? 0) - trail.metres) < 1)
        // The page of a saved route says exactly what the page of the trail said.
        let saved = TrailProfile(zip(route.distances(), route.points).map { .init(at: $0, metres: $1.height ?? 0) })
        #expect(saved.up == profile.up && saved.down == profile.down && saved.grade == profile.grade && abs(saved.seconds - profile.seconds) < 1)
    }
}
