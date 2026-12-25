import Outland
import Testing
@testable import Trails

struct WalkedTrailsTests {
    /// Metres north and east of a famous valley.
    static func place(_ north: Double, _ east: Double) -> MapPlace {
        MapPlace(latitude: 38.57 + north / 111_195, longitude: -78.29 + east / (111_195 * 0.78))
    }

    /// A kilometre to the east.
    static let trail = Trail(id: "t", name: "Ridge", way: [place(0, 0), place(0, 500), place(0, 1000)])

    static func share(_ tracks: [[MapPlace]]) -> Double { walked(tracks, among: [trail])["t"] ?? 0 }

    @Test func aTrackBesideItCountsOnlyWhenItIsNear() {
        #expect(Self.share([[Self.place(15, 0), Self.place(15, 1000)]]) > 0.99)
        #expect(Self.share([[Self.place(40, 0), Self.place(40, 1000)]]) == 0)
    }

    @Test func crossingItIsNotWalkingIt() {
        #expect(Self.share([[Self.place(-500, 500), Self.place(500, 500)]]) < 0.1)
    }

    @Test func thereAndBackCountsOnce() {
        let there = [Self.place(2, 0), Self.place(-3, 1000), Self.place(4, 0)]
        #expect(Self.share([there]) > 0.99 && Self.share([there]) <= 1)
    }

    @Test func aPartOfItIsAShare() {
        #expect(abs(Self.share([[Self.place(0, 0), Self.place(0, 400)]]) - 0.42) < 0.03)
    }

    @Test func twoWalksWithAGapAddUp() {
        let share = Self.share([[Self.place(0, 0), Self.place(0, 420)], [Self.place(0, 580), Self.place(0, 1000)]])
        #expect(abs(share - 0.89) < 0.03)
    }

    @Test func noTracksNoTrails() {
        #expect(walked([], among: [Self.trail]).isEmpty)
        #expect(walked([[Self.place(0, 0)]], among: []).isEmpty)
    }
}
