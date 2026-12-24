import Foundation
import WatchLink

/// A KML file as a route: the lines and tracks of its placemarks, at any depth; outlines of areas only when there is no
/// other line. Placemarks of one point are the marked places.
enum KML {
    static func route(_ data: Data) -> Route? {
        let reader = Reader()
        guard reader.read(data, root: "kml") else { return nil }
        let isOpen = reader.lines.contains { $0.points.count > 1 }
        return reader.draft.route(isOpen ? reader.lines : reader.rings, waypoints: reader.waypoints,
                                  name: reader.document.isEmpty ? reader.folder : reader.document)
    }

    private final class Reader: XMLWalk {
        var document = "", folder = ""
        var lines: [RouteLine] = [], rings: [RouteLine] = []
        var waypoints: [Route.Waypoint] = []
        private var name = "", note = ""
        /// Where the placemark being read begins among the lines and rings.
        private var first = (line: 0, ring: 0)
        private var places: [Route.Point] = []
        /// The track being read, and whether several make one.
        private var track = RouteLine()
        private var isMultiTrack = false

        override func begin(_ element: String, _ attributes: [String: String]) -> Bool {
            switch element {
            case "Placemark":
                (name, note, places, first) = ("", "", [], (lines.count, rings.count))
            case "MultiTrack": (track, isMultiTrack) = (RouteLine(), true)
            case "Track": if !isMultiTrack { track = RouteLine() }
            case "name", "description", "coordinates", "coord": return true
            default: break
            }
            return false
        }

        override func end(_ element: String, _ text: String) {
            switch element {
            case "name":
                switch around {
                case "Placemark": name = text
                case "Document": if document.isEmpty { document = Self.withoutEnding(text) }
                case "Folder": if folder.isEmpty { folder = Self.withoutEnding(text) }
                default: break
                }
            case "description": if around == "Placemark" { note = text }
            case "coordinates":
                switch around {
                case "LineString": lines.append(line(of: text))
                case "LinearRing": rings.append(line(of: text))
                case "Point": positions(text) { places.append($0) }
                default: break
                }
            case "coord":
                let numbers = text.split(whereSeparator: \.isWhitespace)
                if numbers.count >= 2,
                   let point = draft.point(latitude: Double(numbers[1]), longitude: Double(numbers[0]),
                                           height: numbers.count > 2 ? Double(numbers[2]) : nil) {
                    track.add(point)
                }
            case "Track": if !isMultiTrack { keepTrack() }
            case "MultiTrack":
                isMultiTrack = false
                keepTrack()
            case "Placemark":
                for index in first.line..<lines.count { lines[index].name = name }
                for index in first.ring..<rings.count { rings[index].name = name }
                waypoints += places.map { Cue.waypoint(at: $0, name: name, notes: [note]) }
            default: break
            }
        }

        private func keepTrack() {
            track.points.dropZeroHeights()
            lines.append(track)
            track = RouteLine()
        }

        private func line(of text: String) -> RouteLine {
            var line = RouteLine()
            positions(text) { line.add($0) }
            line.points.dropZeroHeights()
            return line
        }

        /// `lon,lat[,height]`, one after the other with white space between. Some files have blanks after the commas
        /// too, so only white space without a comma ends a position.
        private func positions(_ text: String, _ each: (Route.Point) -> Void) {
            let utf8 = text.utf8
            var numbers: [Double?] = []
            var hasComma = false
            var at = utf8.startIndex
            func finish() {
                if numbers.count >= 2,
                   let point = draft.point(latitude: numbers[1], longitude: numbers[0],
                                           height: numbers.count > 2 ? numbers[2] : nil) {
                    each(point)
                }
                numbers.removeAll(keepingCapacity: true)
            }
            func isSeparator(_ byte: UInt8) -> Bool {
                byte == UInt8(ascii: ",") || byte == 32 || (9...13).contains(byte)
            }
            while at < utf8.endIndex, !draft.isTooBig {
                if isSeparator(utf8[at]) {
                    hasComma = hasComma || utf8[at] == UInt8(ascii: ",")
                    utf8.formIndex(after: &at)
                    continue
                }
                if !hasComma || numbers.count >= 3 { finish() }
                hasComma = false
                let start = at
                while at < utf8.endIndex, !isSeparator(utf8[at]) { utf8.formIndex(after: &at) }
                numbers.append(Double(text[start..<at]))
            }
            finish()
        }

        /// Some programs name the document after its file.
        private static func withoutEnding(_ name: String) -> String {
            [".kml", ".kmz", ".gpx"].contains { name.lowercased().hasSuffix($0) } ? String(name.dropLast(4)) : name
        }
    }
}
