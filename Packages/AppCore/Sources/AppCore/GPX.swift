import Foundation
import WatchLink

/// A GPX file as a route: its tracks, all their segments in order, or without a track its planned routes. Its waypoints
/// are the marked places; beside a track, the points of its planned routes that say a turn are turn hints.
public enum GPX {
    /// Nil for anything that is not a whole GPX file with a line in it.
    public static func route(_ data: Data) -> Route? {
        let reader = Reader()
        guard reader.read(data, root: "gpx") else { return nil }
        let isTracked = reader.tracks.contains { $0.points.count > 1 }
        return reader.draft.route(isTracked ? reader.tracks : reader.planned,
                                  waypoints: reader.waypoints + (isTracked ? reader.hints : []), name: reader.name)
    }

    private final class Reader: XMLWalk {
        var name = ""
        var tracks: [RouteLine] = [], planned: [RouteLine] = []
        var waypoints: [Route.Waypoint] = [], hints: [Route.Waypoint] = []
        private var line = RouteLine()
        private var point: Route.Point?
        /// What the marked place or route point being read says about itself.
        private var says: [String: String] = [:]

        override func begin(_ element: String, _ attributes: [String: String]) -> Bool {
            switch element {
            case "trk", "rte": line = RouteLine()
            case "trkpt", "rtept", "wpt":
                point = draft.point(latitude: attributes["lat"].flatMap(Double.init),
                                    longitude: attributes["lon"].flatMap(Double.init))
                if !says.isEmpty { says = [:] }
            case "name", "type", "ele", "sym", "cmt", "desc": return true
            default: break
            }
            return false
        }

        override func end(_ element: String, _ text: String) {
            switch element {
            case "ele": if let height = Double(text), height.isFinite { point?.height = height }
            case "name", "type", "sym", "cmt", "desc": keep(element, text)
            case "trkpt": if let point { line.add(point) }
            case "rtept":
                guard let point else { break }
                line.add(point)
                if !says.isEmpty {
                    let hint = waypoint(at: point)
                    if let kind = hint.kind, Cue.turns.contains(kind) { hints.append(hint) }
                }
            case "wpt": if let point { waypoints.append(waypoint(at: point)) }
            case "trk": tracks.append(line)
            case "rte": planned.append(line)
            default: break
            }
        }

        private func keep(_ element: String, _ text: String) {
            guard !text.isEmpty else { return }
            switch around {
            case "trk", "rte":
                if element == "name", line.name.isEmpty { line.name = text }
                if element == "type", line.kind.isEmpty { line.kind = text }
            case "wpt", "rtept": says[element] = text
            case "metadata", "gpx": if element == "name" { name = text }
            default: break
            }
        }

        private func waypoint(at point: Route.Point) -> Route.Waypoint {
            Cue.waypoint(at: point, name: says["name"] ?? "", notes: [says["cmt"], says["desc"]].compactMap(\.self),
                         symbols: [says["sym"], says["type"]].compactMap(\.self))
        }
    }
}
