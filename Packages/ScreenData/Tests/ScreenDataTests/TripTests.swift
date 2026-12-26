import Foundation
import Testing
@testable import ScreenData

struct TripTests {
    /// Metres north and east of a made-up spot.
    static func at(_ north: Double, _ east: Double = 0) -> Place {
        Place(latitude: 38.5 + north / 111_320, longitude: -78.3 + east / (111_320 * cos(38.5 * .pi / 180)))
    }

    /// Straight north, a point every 20 m and every quarter of a minute.
    static func walk(to length: Double, detour: ClosedRange<Double>? = nil, aside: Double = 200) -> [TrailMatch.Step] {
        stride(from: 0, through: length, by: 20).map { north in
            let isOff = detour?.contains(north) == true
            return TrailMatch.Step(place: at(north, isOff ? aside : 0), minute: north / 80)
        }
    }

    static func route(_ id: String, _ name: String = "", from: Double = 0, to: Double, east: Double = 0) -> TrailMatch.Candidate {
        TrailMatch.Candidate(id: id, name: name, line: [at(from, east), at(to, east)])
    }

    @Test func theBetterLineWinsAndAnotherPlaceDoesNotFit() {
        let found = TrailMatch.best(Self.walk(to: 2000), name: nil, among: [
            Self.route("far", to: 2000, east: 500), Self.route("half", to: 4000), Self.route("whole", to: 2000),
        ])
        #expect(found?.id == "whole")
        #expect(found?.isAll == true)
        #expect(TrailMatch.best(Self.walk(to: 2000), name: nil, among: [Self.route("far", to: 2000, east: 500)]) == nil)
    }

    @Test func theNameOfTheRecordingWins() {
        let found = TrailMatch.best(Self.walk(to: 2000), name: "Ridge", among: [
            Self.route("exact", to: 2000), Self.route("named", "Ridge", to: 3000),
        ])
        #expect(found?.id == "named")
    }

    /// 60 % of one of the two is enough: a long route partly walked, a short one inside a long walk.
    @Test func eitherShareIsEnough() {
        let part = TrailMatch.best(Self.walk(to: 1000), name: nil, among: [Self.route("long", to: 5000)])
        #expect(part?.onRoute == 1)
        #expect(abs((part?.covered ?? 0) - 0.21) < 0.03)
        #expect(TrailMatch.best(Self.walk(to: 5000), name: nil, among: [Self.route("short", to: 1000)])?.id == "short")
        #expect(TrailMatch.best(Self.walk(to: 5000), name: nil, among: [Self.route("half", from: 4000, to: 9000)]) == nil)
    }

    @Test func howFarOffAndHowLong() {
        let walk = Self.walk(to: 2000, detour: 800...1200)
        let found = TrailMatch.best(walk, name: nil, among: [Self.route("r", to: 2000)])
        #expect(abs((found?.farthest ?? 0) - 200) < 5)
        // 400 m at 80 m a minute.
        #expect(abs((found?.secondsOff ?? 0) - 300) < 30)
        #expect(abs((found?.onRoute ?? 0) - 0.67) < 0.1)
    }

    @Test func aBoxFarAwayIsLeftOut() {
        let walk = Self.walk(to: 2000)
        #expect(TrailMatch.couldBe(walk, [Self.at(1000, 100), Self.at(3000, 900)]))
        #expect(!TrailMatch.couldBe(walk, [Self.at(9000), Self.at(12000)]))
    }

    @Test func standingAndPausesAreStops() {
        // Walks 1 m/s, stands for ten minutes with a jitter of a few metres, walks on; then a five-minute pause.
        var fixes: [Stop.Fix] = []
        for t in stride(from: 0.0, through: 300, by: 5) { fixes.append(.init(time: t, place: Self.at(t))) }
        for t in stride(from: 305.0, through: 900, by: 5) {
            fixes.append(.init(time: t, place: Self.at(300 + (Int(t) % 10 == 0 ? 3 : -3))))
        }
        for t in stride(from: 905.0, through: 1200, by: 5) { fixes.append(.init(time: t, place: Self.at(t - 600))) }
        for t in stride(from: 1500.0, through: 1600, by: 5) { fixes.append(.init(time: t, place: Self.at(t - 900))) }
        let stops = Stop.spans(fixes, pauses: [(1200, 1500)])
        #expect(stops.count == 2)
        #expect(abs((stops.first.map { $0.to - $0.from } ?? 0) - 600) < 30)
        #expect(abs((stops.last.map { $0.to - $0.from } ?? 0) - 300) < 20)
    }

    @Test func theLongestClimbSkipsFlatAndEndsAtADrop() {
        // 1 km flat, 100 m up over 1 km, 40 m down, 60 m up.
        let heights = [500.0, 500, 550, 600, 560, 620]
        let climb = Climb.longest(heights: heights, metres: [0, 1000, 1500, 2000, 2400, 3000])
        #expect(climb == Climb(gain: 100, length: 1000))
        #expect(Climb.longest(heights: [500, 540], metres: [0, 100]) == nil)
    }

    @Test func marksThinOutSoThatTheyDoNotCrowd() {
        let all = Array(1...30)
        #expect(ActivityPage.markStep(inSight: all, pointsApart: 100) == 5)
        #expect(ActivityPage.markStep(inSight: Array(1...8), pointsApart: 100) == 1)
        #expect(ActivityPage.markStep(inSight: Array(1...8), pointsApart: 15) == 5)
        #expect(ActivityPage.markStep(inSight: all, pointsApart: 0.1) == nil)
    }

    @Test func theSampleHikeHasItsStopsAndTheWayItsPieces() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "trip-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let sample = try SampleWatch(.normal, day: SampleWatch.pictureDay, folder: folder)
        let row = try #require(try sample.pages.activities(limit: 40).first { $0.doing == .hiking })
        let page = try #require(try sample.pages.activity(row.id))
        #expect(page.stops.filter(\.isBreak).count == 3)
        #expect(page.facts.breaks == 3)
        #expect(page.highestPoint != nil && page.endsAtStart)
        // The walk left the planned route once, and the whole of it was walked but for that.
        let walk = page.moments.compactMap { m in m.place.map { TrailMatch.Step(place: $0, minute: m.minute) } }
        let planned = sample.plannedHike.map { Place(latitude: $0.latitude, longitude: $0.longitude) }
        let found = try #require(TrailMatch.best(walk, name: page.recordedName,
                                                 among: [.init(id: "p", name: "Walnut Creek loop", line: planned)]))
        #expect(found.farthest > 120 && found.farthest < 220)
        #expect(found.covered > 0.95)
        // Cut by colour, no piece of the way is lost.
        let pieces = page.wayPieces(shades: page.shades(.height))
        var segments = 0
        for piece in pieces.values.flatMap(\.self) { segments += piece.count - 1 }
        #expect(segments == page.moments.count - 1)
    }
}
