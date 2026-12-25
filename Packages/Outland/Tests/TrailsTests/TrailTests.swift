import Foundation
import Outland
import Testing
@testable import Trails

/// Metres to the east and the north of a place in the middle of nowhere.
func place(_ east: Double, _ north: Double) -> MapPlace {
    MapPlace(latitude: 45 + north / 111_195, longitude: 10 + east / 111_195 / cos(45 * .pi / 180))
}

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
        #expect(climb.grade == .veryHard)
        #expect(profile(0, 30, every: 3000).grade == .easy)
        #expect(profile(0, 200, every: 5000).grade == .moderate)
        #expect(profile(0, 450, every: 6000).grade == .hard)
    }
}
