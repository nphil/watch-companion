import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import WatchData
import WatchLink

/// A GPX file as a route: its tracks, all their segments in order, or without a track its planned routes. Its waypoints
/// are the marked places.
public enum GPX {
    /// Nil for anything that is not a whole GPX file with a line in it.
    public static func route(_ data: Data) -> Route? {
        let reader = Reader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        // A file cut off can parse without an error: the outer element has to have ended too.
        guard parser.parse(), reader.isGPX, reader.isWhole else { return nil }
        let line = reader.track.points.isEmpty ? reader.planned : reader.track
        guard line.points.count > 1 else { return nil }
        let name = [line.name, reader.name].first { !$0.isEmpty } ?? ""
        return Route(name: name, sport: sport(line.kind), points: line.points, waypoints: reader.waypoints)
    }

    private static func sport(_ kind: String) -> Sport {
        let kind = kind.lowercased()
        let words: [(Sport, [String])] = [
            (.hiking, ["hik", "trek"]), (.running, ["run"]), (.cycling, ["cycl", "bik", "ride"]), (.walking, ["walk"]),
            (.mountaineering, ["mountaineer", "climb"]),
        ]
        return words.first { $0.1.contains { kind.contains($0) } }?.0 ?? .generic
    }

    private struct Line {
        var name = "", kind = ""
        var points: [Route.Point] = []
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var isGPX = false, isWhole = false
        var name = ""
        var track = Line(), planned = Line()
        var waypoints: [Route.Waypoint] = []
        /// The elements around the one being read.
        private var path: [String] = []
        /// What the element being read holds, gathered only where it is wanted.
        private var text: String?
        private var point: Route.Point?
        private var waypointName = ""

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String]) {
            let element = Self.local(element)
            if path.isEmpty { isGPX = element == "gpx" }
            path.append(element)
            switch element {
            case "trkpt", "rtept", "wpt": (point, waypointName) = (Self.place(attributes), "")
            case "name", "type", "ele": text = ""
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters characters: String) {
            text?.append(characters)
        }

        func parser(_ parser: XMLParser, foundCDATA block: Data) {
            text?.append(String(decoding: block, as: UTF8.self))
        }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            let element = Self.local(element)
            path.removeLast()
            if path.isEmpty { isWhole = true }
            var value = text ?? ""
            // Most values stand bare, and trimming every height would take longer than reading it.
            if value.first?.isWhitespace == true || value.last?.isWhitespace == true {
                value = value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            text = nil
            let around = path.last ?? ""
            switch element {
            case "ele": if let height = Double(value), height.isFinite { point?.height = height }
            case "name": keep(name: value, of: around)
            case "type":
                if around == "trk", track.kind.isEmpty { track.kind = value }
                if around == "rte", planned.kind.isEmpty { planned.kind = value }
            case "trkpt": if let point { track.points.append(point) }
            case "rtept": if let point { planned.points.append(point) }
            case "wpt":
                if let point {
                    waypoints.append(Route.Waypoint(name: waypointName, latitude: point.latitude,
                                                    longitude: point.longitude))
                }
            default: break
            }
        }

        private func keep(name value: String, of element: String) {
            switch element {
            case "trk": if track.name.isEmpty { track.name = value }
            case "rte": if planned.name.isEmpty { planned.name = value }
            case "wpt": waypointName = value
            case "metadata", "gpx": name = value
            default: break
            }
        }

        /// Without a prefix: `gpx:trkpt` is a `trkpt`.
        private static func local(_ element: String) -> String {
            guard element.utf8.contains(UInt8(ascii: ":")), let colon = element.lastIndex(of: ":") else { return element }
            return String(element[element.index(after: colon)...])
        }

        private static func place(_ attributes: [String: String]) -> Route.Point? {
            guard let latitude = attributes["lat"].flatMap(Double.init), let longitude = attributes["lon"].flatMap(Double.init),
                  abs(latitude) <= 90, abs(longitude) <= 180 else { return nil }
            return Route.Point(latitude: latitude, longitude: longitude)
        }
    }
}
