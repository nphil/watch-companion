import Foundation
import Testing
import WatchData
import WatchLink
@testable import AppCore

/// Files shaped like the exports of the usual services, with made-up places around 0.5, 0.5.
struct RouteReaderTests {
    private typealias Waypoint = Route.Waypoint

    private static func read(_ text: String) -> Route? { RouteReader.route(Data(text.utf8)) }

    /// Points going north from `from`, 11 m apart unless `step` says, as `lat, lon, height`.
    private static func way(_ count: Int, from: Double = 0.5,
                            step: Double = 0.0001) -> [(lat: Double, lon: Double, height: Int)] {
        (0..<count).map { (from + Double($0) * step, 0.5, 100 + $0) }
    }

    private static func gpx(_ body: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="test" xmlns="http://www.topografix.com/GPX/1/1">\(body)</gpx>
        """
    }

    private static func segment(_ points: [(lat: Double, lon: Double, height: Int)]) -> String {
        "<trkseg>" + points.map { "<trkpt lat=\"\($0.lat)\" lon=\"\($0.lon)\"><ele>\($0.height)</ele></trkpt>" }.joined()
            + "</trkseg>"
    }

    private static let cueGPX = gpx("""
        <metadata><name>Loop of the Mill</name></metadata>
        <wpt lat="0.5002" lon="0.5"><name>Old pump</name><sym>Drinking Water</sym></wpt>
        <wpt lat="0.5003" lon="0.5"><name>Viewpoint</name><type>Summit</type></wpt>
        <rte><name>Cues</name>
          <rtept lat="0.5001" lon="0.5"><name>Left</name><sym>Left</sym><cmt>Turn left onto Elm Way</cmt></rtept>
          <rtept lat="0.5002" lon="0.5"><name>Slight right</name><desc>Slight right to stay on Elm Way</desc></rtept>
          <rtept lat="0.5003" lon="0.5"><name>Make a U-turn</name></rtept>
          <rtept lat="0.5004" lon="0.5"><name>Just a shaping point</name></rtept>
        </rte>
        <trk><name>Loop</name><type>cycling</type>\(segment(way(6)))
          <extensions><name>Not the name</name><ele>9000</ele></extensions></trk>
        """)

    private static let tcx = """
        <?xml version="1.0" encoding="UTF-8"?>
        <TrainingCenterDatabase xmlns="urn:training-center">
        <Folders><Courses><CourseFolder Name="Courses"><CourseNameRef><Id>Pond ride</Id></CourseNameRef></CourseFolder></Courses></Folders>
        <Courses><Course><Name>Pond ride</Name><Lap><TotalTimeSeconds>60</TotalTimeSeconds></Lap>
        <Track>\(way(3).map(trackpoint).joined())</Track><Track>\(way(3, from: 0.5003).map(trackpoint).joined())</Track>
        <CoursePoint><Name>Turn left </Name><Time>2020-01-01T00:00:00Z</Time><Position><LatitudeDegrees>0.5001</LatitudeDegrees><LongitudeDegrees>0.5</LongitudeDegrees></Position><PointType>Left</PointType><Notes>Turn left onto Reed Lane</Notes></CoursePoint>
        <CoursePoint><Name>Right</Name><Position><LatitudeDegrees>0.5002</LatitudeDegrees><LongitudeDegrees>0.5</LongitudeDegrees></Position><PointType>Generic</PointType><Notes>Keep right at the fork</Notes></CoursePoint>
        <CoursePoint><Name>Top</Name><Position><LatitudeDegrees>0.5004</LatitudeDegrees><LongitudeDegrees>0.5</LongitudeDegrees></Position><PointType>Summit</PointType></CoursePoint>
        </Course></Courses></TrainingCenterDatabase>
        """

    private static func trackpoint(_ p: (lat: Double, lon: Double, height: Int)) -> String {
        "<Trackpoint><Position><LatitudeDegrees>\(p.lat)</LatitudeDegrees><LongitudeDegrees>\(p.lon)</LongitudeDegrees></Position><AltitudeMeters>\(p.height)</AltitudeMeters></Trackpoint>"
    }

    private static let kml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <kml xmlns="http://www.opengis.net/kml/2.2" xmlns:gx="http://www.google.com/kml/ext/2.2">
        <Document><name>My map.kml</name><Folder><name>Layer</name>
        <Placemark><name>Area</name><Polygon><outerBoundaryIs><LinearRing><coordinates>
          0.4,0.4,0 0.6,0.4,0 0.6,0.6,0 0.4,0.4,0
        </coordinates></LinearRing></outerBoundaryIs></Polygon></Placemark>
        <Placemark><name>Spring</name><description><![CDATA[<b>Cold</b> water]]></description><Point><coordinates>0.5,0.5002,0</coordinates></Point></Placemark>
        <Placemark><name>Canal path</name><ExtendedData><Data name="x"><value>1</value></Data></ExtendedData><LineString><tessellate>1</tessellate><coordinates>
          0.5, 0.5, 0   0.5,0.5001,0
          0.5 ,0.5002 ,0
        </coordinates></LineString></Placemark>
        </Folder></Document></kml>
        """

    private static let geojson = """
        {"type": "FeatureCollection", "features": [
          {"type": "Feature", "geometry": {"type": "Point", "coordinates": [0.5, 0.5001]},
           "properties": {"class": "Marker", "title": "Old \\"Mill\\" tap", "marker-symbol": "water"}},
          {"type": "Feature", "id": "a", "properties": {"title": "Quarry \\u00e9\\ud83d\\ude00", "sport": "hiking", "extra": [true, null, {"a": []}]},
           "geometry": {"type": "LineString", "coordinates": [[0.5, 0.5, 100, 1700000000000], [0.5, 0.5001, 110.5], [5e-1, 0.5002, 120]]}}
        ]}
        """

    @Test func readsGPXWithPlacesAndTurnHints() throws {
        let route = try #require(Self.read(Self.cueGPX))
        #expect(route.name == "Loop" && route.sport == .cycling && route.points.count == 6)
        #expect(route.points.map(\.height) == [100, 101, 102, 103, 104, 105])
        #expect(route.waypoints.map(\.name) == ["Old pump", "Viewpoint", "Turn left onto Elm Way",
                                                "Slight right to stay on Elm Way", "Make a U-turn"])
        #expect(route.waypoints.map(\.kind) == [.water, .summit, .left, .slightRight, .turnBack])
    }

    @Test func readsATCXCourse() throws {
        let route = try #require(Self.read(Self.tcx))
        #expect(route.name == "Pond ride" && route.points.count == 6 && route.points.first?.height == 100)
        #expect(route.waypoints.map(\.name) == ["Turn left onto Reed Lane", "Keep right at the fork", "Top"])
        #expect(route.waypoints.map(\.kind) == [.left, .slightRight, .summit])
    }

    @Test func readsTheLapsOfATCXActivity() throws {
        let route = try #require(Self.read("""
        <TrainingCenterDatabase><Activities><Activity Sport="Running"><Id>2020-01-01T00:00:00Z</Id>
        <Lap><Track>\(Self.way(3).map(Self.trackpoint).joined())<Trackpoint><HeartRateBpm><Value>90</Value></HeartRateBpm></Trackpoint></Track></Lap>
        <Lap><Track>\(Self.way(3, from: 0.5003).map(Self.trackpoint).joined())</Track></Lap>
        </Activity></Activities></TrainingCenterDatabase>
        """))
        #expect(route.name == "" && route.sport == .running && route.points.count == 6)
    }

    @Test func readsKMLLinesAndPointsButNoHeightsOfZero() throws {
        let route = try #require(Self.read(Self.kml))
        #expect(route.name == "Canal path" && route.points.map(\.latitude) == [0.5, 0.5001, 0.5002])
        #expect(route.points.allSatisfy { $0.height == nil && $0.longitude == 0.5 })
        #expect(route.waypoints == [Waypoint(name: "Spring", latitude: 0.5002, longitude: 0.5)])
    }

    @Test func readsKMLTracksAndOutlinesWhenThereIsNothingElse() throws {
        let track = try #require(Self.read("""
        <kml xmlns:gx="g"><Document><name>Day out</name><Placemark><gx:MultiTrack>
        <gx:Track><when>2020-01-01T00:00:00Z</when><gx:coord>0.5 0.5 10</gx:coord><gx:coord>0.5 0.5001 11</gx:coord></gx:Track>
        <gx:Track><gx:coord>0.5 0.6 12</gx:coord></gx:Track>
        </gx:MultiTrack></Placemark></Document></kml>
        """))
        #expect(track.name == "Day out" && track.points.map(\.height) == [10, 11, 12])
        let ring = try #require(Self.read("""
        <kml><Placemark><name>Field</name><MultiGeometry><LinearRing><coordinates>0.5,0.5 0.5,0.501 0.501,0.501 0.5,0.5</coordinates></LinearRing></MultiGeometry></Placemark></kml>
        """))
        #expect(ring.name == "Field" && ring.points.count == 4)
    }

    @Test func readsGeoJSON() throws {
        let route = try #require(Self.read(Self.geojson))
        #expect(route.name == "Quarry é😀" && route.sport == .hiking)
        #expect(route.points.map(\.height) == [100, 110.5, 120])
        #expect(route.waypoints == [Waypoint(name: "Old \"Mill\" tap", latitude: 0.5001, longitude: 0.5, kind: .water)])
        let bare = try #require(Self.read(#"{"type":"MultiLineString","coordinates":[[[0.5,0.5,0],[0.5,0.5001,0]],[[0.5,0.5001,0],[0.5,0.5002,0]]]}"#))
        #expect(bare.points.count == 3 && bare.points.allSatisfy { $0.height == nil })
    }

    @Test func joinsLinesThatGoOnAndTurnsThoseDrawnBackwards() throws {
        // Longer than the gap that still joins (333 m), and shorter than it (22 m), 111 m and 11 m apart.
        for (count, step, next) in [(4, 0.001, 0.004), (3, 0.0001, 0.0003)] {
            let a = Self.way(count, step: step), b = Self.way(count, from: 0.5 + next, step: step)
            let c = Self.way(count, from: 0.5 + 2 * next, step: step), far = Self.way(2, from: 0.7)
            for lines in [[a, b, c], [a.reversed(), b, c], [a, b.reversed(), c.reversed()], [far, a, b, c]] {
                let route = try #require(Self.read(Self.gpx(lines.map { "<trk>\(Self.segment($0))</trk>" }.joined())))
                #expect(route.points.map(\.latitude) == (a + b + c).map(\.lat), "\(lines.map { $0[0].lat })")
            }
            // Lines all the way backwards give the way backwards, not a jumble.
            let back = try #require(Self.read(Self.gpx([c, b, a].map { "<trk>\(Self.segment($0.reversed()))</trk>" }.joined())))
            #expect(back.points.map(\.latitude) == (a + b + c).map(\.lat).reversed())
        }
    }

    @Test func takesTheLongestOfLinesFarApartAndNamesIt() throws {
        let file = Self.gpx("""
        <metadata><name>Two ways</name></metadata>
        <trk><name>Short</name>\(Self.segment(Self.way(3)))</trk>
        <trk><name>Long</name>\(Self.segment(Self.way(8, from: 0.6)))</trk>
        <trk><name>Long</name>\(Self.segment(Self.way(8, from: 0.6)))</trk>
        """)
        let route = try #require(Self.read(file))
        #expect(route.name == "Long" && route.points.count == 8)
        // Stages with names of their own are one way, which the file names.
        let stages = try #require(Self.read(Self.gpx("""
        <metadata><name>Two ways</name></metadata>
        <trk><name>One</name>\(Self.segment(Self.way(3)))</trk><trk><name>Two</name>\(Self.segment(Self.way(3, from: 0.5003)))</trk>
        """)))
        #expect(stages.name == "Two ways" && stages.points.count == 6)
    }

    @Test func dropsPlacesThatAreNoneAndPointsTwice() throws {
        let route = try #require(Self.read("""
        {"type":"LineString","coordinates":[[0.5,0.5],[0.5,0.5],[181,0.5],[0.5,91],[1e999,0.5],[0.5,0.6]]}
        """))
        #expect(route.points.map(\.latitude) == [0.5, 0.6])
        #expect(Self.read(#"{"type":"LineString","coordinates":[[0.5,0.5],[0.5,0.5]]}"#) == nil)
        #expect(Self.read(Self.gpx("<trk><trkseg><trkpt lat=\"nan\" lon=\"0\"/><trkpt lat=\"inf\" lon=\"0\"/></trkseg></trk>")) == nil)
    }

    @Test func givesNothingForMoreThanHalfAMillionPoints() {
        let positions = (0...500_000).map { "[0.5,\(Double($0 % 2) / 1000)]" }.joined(separator: ",")
        #expect(Self.read(#"{"type":"LineString","coordinates":[\#(positions)]}"#) == nil)
    }

    @Test func readsOldWesternEncodings() {
        let text = Self.gpx("<trk><name>Weg é</name>\(Self.segment(Self.way(3)))</trk>")
            .replacingOccurrences(of: "UTF-8", with: "ISO-8859-1")
        #expect(RouteReader.route(text.data(using: .isoLatin1)!)?.name == "Weg é")
    }

    @Test func readsALargeFileAndUTF16() throws {
        // Past the 10 MB an XML parser takes in one piece unless it is fed well.
        let points = (0..<200_000).map {
            "<trkpt lat=\"\(0.5 + Double($0) / 1_000_000)\" lon=\"0.5\"><ele>1</ele><time>2020-01-01T00:00:00Z</time></trkpt>"
        }.joined()
        #expect(Self.read(Self.gpx("<trk><trkseg>\(points)</trkseg></trk>"))?.points.count == 200_000)
        let text = Self.gpx("<trk><name>Weg é</name>\(Self.segment(Self.way(3)))</trk>")
            .replacingOccurrences(of: "UTF-8", with: "UTF-16")
        for encoding in [String.Encoding.utf16LittleEndian, .utf16BigEndian] {
            let mark: [UInt8] = encoding == .utf16LittleEndian ? [0xFF, 0xFE] : [0xFE, 0xFF]
            let data = Data(mark) + text.data(using: encoding)!
            #expect(RouteReader.route(data)?.name == "Weg é")
        }
        #expect(RouteReader.route(Data([0xEF, 0xBB, 0xBF]) + Data(Self.cueGPX.utf8))?.points.count == 6)
    }

    // MARK: KMZ

    private struct Entry {
        var name: String
        var bytes: [UInt8]
        var method = 0
        /// What the headers claim, when it is not the truth.
        var claimed: Int?
    }

    private static func zip(_ entries: [Entry]) -> Data {
        func number(_ value: Int, _ size: Int) -> [UInt8] { (0..<size).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) } }
        var out: [UInt8] = [], directory: [UInt8] = []
        for entry in entries {
            let name = [UInt8](entry.name.utf8)
            let sizes = number(0, 4) + number(entry.bytes.count, 4) + number(entry.claimed ?? entry.bytes.count, 4)
                + number(name.count, 2) + number(0, 2)
            directory += number(0x0201_4B50, 4) + number(20, 2) + number(20, 2) + number(0, 2) + number(entry.method, 2)
            directory += number(0, 4) + sizes + number(0, 2) + number(0, 2) + number(0, 2) + number(0, 4)
            directory += number(out.count, 4) + name
            out += number(0x0403_4B50, 4) + number(20, 2) + number(0, 2) + number(entry.method, 2) + number(0, 4)
            out += sizes + name + entry.bytes
        }
        let start = out.count
        out += directory
        out += number(0x0605_4B50, 4) + number(0, 4) + number(entries.count, 2) + number(entries.count, 2)
        out += number(directory.count, 4) + number(start, 4) + number(0, 2)
        return Data(out)
    }

    /// Deflate with one block that stores its bytes as they are.
    private static func stored(_ text: String) -> [UInt8] {
        let bytes = [UInt8](text.utf8), n = bytes.count
        return [1, UInt8(n & 255), UInt8(n >> 8), UInt8(~n & 255), UInt8(~n >> 8 & 255)] + bytes
    }

    /// Deflate of `1 + 258 * times` zeros, 13 bits of input for every 258 of them.
    private static func bomb(_ times: Int) -> [UInt8] {
        var out: [UInt8] = [], held = 0, bits = 0
        func put(_ value: Int, _ count: Int) {
            bits |= value << held
            held += count
            while held >= 8 {
                out.append(UInt8(bits & 255))
                bits >>= 8
                held -= 8
            }
        }
        put(1, 1)  // last block
        put(1, 2)  // the fixed codes
        put(0x0C, 8)  // a zero: code 00110000, first bit first
        for _ in 0..<times {
            put(0xA3, 8)  // length 258: code 11000101
            put(0, 5)  // from one back
        }
        put(0, 7)  // end
        put(0, 7)
        return out
    }

    @Test func readsKMZStoredOrDeflated() {
        let other = Entry(name: "files/icon.png", bytes: [1, 2, 3])
        let doc = Entry(name: "doc.kml", bytes: [UInt8](Self.kml.utf8))
        let deflated = Entry(name: "Map.KML", bytes: Self.stored(Self.kml), method: 8)
        let wrong = Entry(name: "a.kml", bytes: [UInt8]("<kml/>".utf8))
        for entries in [[other, doc], [other, deflated], [wrong, doc]] {
            #expect(RouteReader.route(Self.zip(entries))?.name == "Canal path")
        }
        #expect(RouteReader.route(Self.zip([other])) == nil)
    }

    @Test func stopsAKMZThatUnpacksToGigabytes() {
        // 4.3 GB, claimed to be 10 bytes.
        let file = Self.zip([Entry(name: "doc.kml", bytes: Self.bomb(1 << 24), method: 8, claimed: 10)])
        #expect(file.count < 30_000_000)
        #expect(RouteReader.route(file) == nil)
    }

    @Test func takesNoKMZWithALyingDirectory() {
        let good = [UInt8](Self.zip([Entry(name: "doc.kml", bytes: [UInt8](Self.kml.utf8))]))
        let end = good.count - 22
        let directory = Int(good[end + 16]) | Int(good[end + 17]) << 8
        // The number of files, where the directory starts, its packed size and where its file starts.
        for at in [end + 10, end + 16, directory + 20, directory + 28, directory + 42] {
            var bad = good
            bad[at] = 0xFF
            bad[at + 1] = 0xFF
            _ = RouteReader.route(Data(bad))
        }
        var past = good
        past.replaceSubrange((directory + 20)..<(directory + 24), with: [0xFF, 0xFF, 0xFF, 0x7F])
        #expect(RouteReader.route(Data(past)) == nil)
    }

    // MARK: Broken and hostile files

    private static var all: [(String, Data)] {
        [("gpx", Data(cueGPX.utf8)), ("tcx", Data(tcx.utf8)), ("kml", Data(kml.utf8)), ("geojson", Data(geojson.utf8)),
         ("kmz", zip([Entry(name: "doc.kml", bytes: stored(kml), method: 8)]))]
    }

    @Test func takesNoFileCutOff() {
        for (name, file) in Self.all {
            let whole = RouteReader.route(file)
            #expect(whole != nil, "\(name)")
            for tenth in 0..<file.count / 10 {
                let route = RouteReader.route(file.prefix(tenth * 10))
                // Only blanks or closing tags that nothing hangs on may be missing from a route.
                #expect(route == nil || route == whole, "\(name) at \(tenth * 10)")
            }
        }
    }

    @Test func survivesChangedBytes() {
        var seed: UInt64 = 7
        func random(_ below: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(below))
        }
        for (_, file) in Self.all {
            for _ in 0..<300 {
                var bytes = [UInt8](file)
                for _ in 0...random(4) { bytes[random(bytes.count)] = UInt8(random(256)) }
                if let route = RouteReader.route(Data(bytes)) { #expect(route.points.count > 1) }
            }
        }
    }

    @Test func refusesEntities() {
        var entities = "<!ENTITY a0 \"aaaaaaaaaa\">"
        for i in 1...9 { entities += "<!ENTITY a\(i) \"\(String(repeating: "&a\(i - 1);", count: 10))\">" }
        let body = "<gpx><trk><name>&a9;</name>\(Self.segment(Self.way(3)))</trk></gpx>"
        let started = ContinuousClock.now
        #expect(Self.read("<?xml version=\"1.0\"?><!-- <x> --><!DOCTYPE gpx [\(entities)]>\(body)") == nil)
        #expect(Self.read("<!DOCTYPE gpx [<!ENTITY x SYSTEM \"file:///etc/hostname\">]><gpx>&x;</gpx>") == nil)
        #expect(ContinuousClock.now - started < .seconds(1))
    }

    /// Each of these takes down the XML parser of Linux if it gets there.
    @Test func keepsFromTheParserWhatCrashesIt() {
        let track = "<trk>\(Self.segment(Self.way(3)))</trk>"
        #expect(Self.read("<gpx><?pa?>\(track)</gpx>") == nil && Self.read("<gpx><?pa  ?>\(track)</gpx>") == nil)
        #expect(Self.read("<gpx><?pa x?>\(track)</gpx>") != nil)
        var bytes = [UInt8]("<gpx><ab cd=\"1\"/>\(track)</gpx>".utf8)
        bytes[11] = 0xEF
        #expect(RouteReader.route(Data(bytes)) == nil)
    }

    @Test func refusesDeepNesting() {
        let deep = 100_000
        #expect(Self.read(String(repeating: "{\"a\":", count: deep) + "1" + String(repeating: "}", count: deep)) == nil)
        #expect(Self.read("{\"type\":" + String(repeating: "[", count: deep)) == nil)
        let open = String(repeating: "<a>", count: deep), close = String(repeating: "</a>", count: deep)
        _ = Self.read("<gpx>\(open)\(close)<trk>\(Self.segment(Self.way(3)))</trk></gpx>")
        _ = Self.read("<kml>" + String(repeating: "<Folder>", count: deep))
    }

    @Test func takesNothingElse() {
        for text in ["", "  ", "not a route", "<html><body/></html>", "[1,2]", "{}", "{\"type\":\"Topology\"}", "PK\u{3}\u{4}"] {
            #expect(Self.read(text) == nil, "\(text)")
        }
        #expect(Self.read(Self.geojson + "x") == nil)
    }
}
