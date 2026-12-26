import Foundation
import Testing
import WatchData
import WatchStore
@testable import ScreenData

/// Recordings with something missing: the page and everything its full map draws has to come out whole.
struct OddHikeTests {
    /// Out and back, a point every five seconds at 1.2 m/s, with 200 m of climb.
    static func hike(minutes: Int = 60, _ change: (Int, inout TrackPoint) -> Bool = { _, _ in true }) -> Activity {
        let start = 1_790_000_000.0
        var activity = Activity(), whole = 0.0
        let count = minutes * 12
        for i in 0...count {
            let north = Double(min(i, count - i)) * 6
            var point = TrackPoint(time: Date(timeIntervalSince1970: start + Double(i) * 5),
                                   latitude: 38.5 + north / 111_320, longitude: -78.3, altitude: 500 + north / 10,
                                   distance: Double(i) * 6, heartRate: 110 + i % 30)
            if change(i, &point) {
                activity.track.append(point)
                whole = max(whole, point.distance ?? 0)
            }
        }
        var session = ActivitySession()
        session.sport = .hiking
        session.name = "Ridge walk"
        session.start = Date(timeIntervalSince1970: start)
        session.elapsedTime = Double(count) * 5
        session.timerTime = session.elapsedTime
        session.distance = whole > 0 ? whole : 2000
        session.ascent = 200
        activity.sessions = [session]
        return activity
    }

    /// The page, after asking it for all that its full map asks for.
    static func page(_ activity: Activity) throws -> ActivityPage {
        var report = WatchReport()
        report.activity = activity
        let pages = try pages([report])
        let row = try #require(try pages.activities(limit: 5).first)
        let page = try #require(try pages.activity(row.id))
        let segments = max(page.moments.count { $0.place != nil } - 1, 0)
        for kind in [Strip.Kind.height, .heart, .speed] {
            let pieces = page.wayPieces(shades: page.shades(kind)).values.flatMap(\.self)
            #expect(pieces.reduce(0) { $0 + $1.count - 1 } == segments)
        }
        for unit in [1000, 1609.344] {
            for mark in page.marks(unit: unit) { #expect(mark.place.latitude.isFinite) }
        }
        for share in [0, 0.001, 0.5, 0.999, 1] {
            _ = page.moment(at: share)
            for strip in page.strips { _ = strip.value(at: share) }
        }
        _ = page.highestPoint
        _ = page.endsAtStart
        // Who has a map to open has a way on it.
        #expect(!page.hasRoute || segments > 0, "a map without a way")
        return page
    }

    @Test func aWholeOne() throws {
        let page = try Self.page(Self.hike())
        #expect(page.recordedName == "Ridge walk" && page.row.doing == .hiking && page.hasRoute && page.endsAtStart)
    }

    @Test func withoutSatellites() throws {
        let page = try Self.page(Self.hike { _, p in (p.latitude, p.longitude, p.distance) = (nil, nil, nil); return true })
        #expect(!page.hasRoute && page.stops.isEmpty && !page.moments.isEmpty)
    }

    @Test func satellitesOnlyFromHalfWay() throws {
        let page = try Self.page(Self.hike { i, p in if i < 360 { (p.latitude, p.longitude) = (nil, nil) }; return true })
        #expect(page.hasRoute)
    }

    @Test func satellitesLostForTwentyMinutes() throws {
        let page = try Self.page(Self.hike { i, p in if 200..<440 ~= i { (p.latitude, p.longitude) = (nil, nil) }; return true })
        #expect(page.stops.allSatisfy { !$0.isBreak }, "twenty minutes of walking are no break")
    }

    @Test func withoutHeightsAndPulse() throws {
        let page = try Self.page(Self.hike { _, p in (p.altitude, p.heartRate) = (nil, nil); return true })
        #expect(page.hasRoute && page.highestPoint == nil && page.facts.longestClimb == nil && page.zones.isEmpty)
    }

    @Test func aQuarterMile() throws {
        let page = try Self.page(Self.hike(minutes: 6))
        #expect(page.hasRoute && page.marks(unit: 1000).isEmpty)
    }

    @Test func aPlaceOnlyNowAndThen() throws {
        _ = try Self.page(Self.hike { i, p in if i % 60 != 0 { (p.latitude, p.longitude) = (nil, nil) }; return true })
        _ = try Self.page(Self.hike { i, p in if i % 400 != 0 { (p.latitude, p.longitude) = (nil, nil) }; return true })
    }

    /// The recorder stopped while they rode, and went on.
    @Test func heldForARide() throws {
        var activity = Self.hike { i, _ in !(300..<360 ~= i) }
        activity.pauses = [DateInterval(start: activity.track.time(at: 299), end: activity.track.time(at: 300))]
        let page = try Self.page(activity)
        #expect(page.hasRoute)
    }

    @Test func withoutDistances() throws {
        #expect(try Self.page(Self.hike { _, p in p.distance = nil; return true }).hasRoute)
    }

    @Test func aLeapOfTheSatellites() throws {
        let page = try Self.page(Self.hike { i, p in if i == 300 { p.latitude = 39.4 }; return true })
        #expect(page.hasRoute)
    }

    @Test func twoPoints() throws {
        #expect(try !Self.page(Self.hike { i, _ in i < 2 }).hasRoute)
    }
}
