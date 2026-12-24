import Foundation
import Testing
import WatchData
import WatchLink
@testable import AppCore

struct GPXTests {
    private static func gpx(_ body: String) -> Data {
        Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1">\(body)</gpx>
        """.utf8)
    }

    private static func points(_ tag: String, _ count: Int, from: Int = 0, heights: Bool = true) -> String {
        (from..<from + count).map { i in
            "<\(tag) lat=\"\(0.5 + Double(i) / 10_000)\" lon=\"0.5\">\(heights ? "<ele>\(100 + i * 10)</ele>" : "")</\(tag)>"
        }.joined()
    }

    @Test func readsATrackOfSeveralSegmentsWithItsWaypoints() throws {
        let file = Self.gpx("""
        <metadata><name>File</name></metadata>
        <wpt lat="0.5001" lon="0.5"><ele>3</ele><name>Spring &amp; hut</name></wpt>
        <trk><name><![CDATA[Ridge]]></name><type>Hiking</type>
        <trkseg>\(Self.points("trkpt", 3))</trkseg><trkseg>\(Self.points("trkpt", 2, from: 3))</trkseg></trk>
        <rte>\(Self.points("rtept", 2))</rte>
        """)
        let route = try #require(GPX.route(file))
        #expect(route.name == "Ridge" && route.sport == .hiking && route.points.count == 5)
        #expect(route.points.map(\.height) == [100, 110, 120, 130, 140])
        #expect(route.waypoints == [Route.Waypoint(name: "Spring & hut", latitude: 0.5001, longitude: 0.5)])
        #expect(abs(route.distances().last! - 44.5) < 0.1 && route.ascent() == 40)
    }

    @Test func readsAPlannedRouteWithoutHeightsOrName() throws {
        let route = try #require(GPX.route(Self.gpx("<rte>\(Self.points("rtept", 4, heights: false))</rte>")))
        #expect(route.name == "" && route.sport == .generic && route.points.count == 4 && route.ascent() == nil)
    }

    @Test func takesNothingElse() {
        let whole = String(decoding: Self.gpx("<trk><trkseg>\(Self.points("trkpt", 9))</trkseg></trk>"), as: UTF8.self)
        #expect(GPX.route(Data(whole.dropLast(20).utf8)) == nil)
        #expect(GPX.route(Data()) == nil && GPX.route(Data("not xml".utf8)) == nil)
        #expect(GPX.route(Data("<kml><trk><trkseg>\(Self.points("trkpt", 9))</trkseg></trk></kml>".utf8)) == nil)
        #expect(GPX.route(Self.gpx("<wpt lat=\"1\" lon=\"1\"/>")) == nil)
        #expect(GPX.route(Self.gpx("<trk><trkseg><trkpt lat=\"91\" lon=\"0\"/><trkpt lat=\"x\" lon=\"0\"/></trkseg></trk>")) == nil)
    }

    @Test func readsALongTrackQuickly() {
        let file = Self.gpx("<trk><trkseg>\(Self.points("trkpt", 100_000))</trkseg></trk>")
        var route: Route?
        let took = ContinuousClock().measure { route = GPX.route(file) }
        #expect(route?.points.count == 100_000)
        print("GPX of 100,000 points: \(took)")
        #expect(took < .seconds(4))
    }
}

struct RouteShelfTests {
    private static let route = Route(name: "Way", points: [
        .init(latitude: 0, longitude: 0, height: 10), .init(latitude: 0.001, longitude: 0, height: 30),
    ])

    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    @Test func keepsRoutesAndWhereTheyWent() async throws {
        let shelf = Shelf<SavedRoute>(folder: folder)
        let id = try await shelf.add(Self.route, file: [1, 2, 3]).id
        await shelf.want(id, true)
        await shelf.heard(.failed(id: id, .interrupted), on: "A")
        let waiting = await Shelf<SavedRoute>(folder: folder).items
        #expect(waiting.map(\.isWanted) == [true] && waiting[0].ascent == 20 && waiting[0].line.count == 2)
        await shelf.heard(.sent(id: id), on: "A")
        var saved = await shelf.items[0]
        #expect(!saved.isWanted && saved.sentTo == "A")
        #expect(await shelf.file(id) == [1, 2, 3])
        #expect(await shelf.route(id) == Self.route)

        await shelf.rename(id, to: "New")
        saved = await shelf.items[0]
        #expect(saved.name == "New" && saved.sentTo == nil)
        #expect(await shelf.file(id) == nil)
        await shelf.heard(.failed(id: id, .refused(.start, code: 2, isOutright: false)), on: "A")
        #expect(await shelf.items[0].failure == .refused)
        await shelf.remove(id)
        #expect(await Shelf<SavedRoute>(folder: folder).items.isEmpty)
        #expect(await shelf.route(id) == nil)
        try? FileManager.default.removeItem(at: folder)
    }
}
