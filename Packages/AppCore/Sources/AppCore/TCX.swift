import Foundation
import WatchLink

/// A Training Center (TCX) file as a route: its courses, or without one its recorded activities, all laps in order.
/// The points of a course are the marked places.
enum TCX {
    static func route(_ data: Data) -> Route? {
        let reader = Reader()
        guard reader.read(data, root: "TrainingCenterDatabase") else { return nil }
        let isCourse = reader.courses.contains { $0.points.count > 1 }
        return reader.draft.route(isCourse ? reader.courses : reader.activities, waypoints: [], name: "")
    }

    private final class Reader: XMLWalk {
        var courses: [RouteLine] = [], activities: [RouteLine] = []
        private var line = RouteLine()
        private var latitude: Double?, longitude: Double?, height: Double?
        /// What the course point being read says about itself.
        private var says: [String: String] = [:]

        override func begin(_ element: String, _ attributes: [String: String]) -> Bool {
            switch element {
            case "Course": line = RouteLine()
            case "Activity": line = RouteLine(kind: attributes["Sport"] ?? "")
            case "Trackpoint", "CoursePoint":
                (latitude, longitude, height) = (nil, nil, nil)
                if !says.isEmpty { says = [:] }
            case "Name", "Sport", "PointType", "Notes", "LatitudeDegrees", "LongitudeDegrees", "AltitudeMeters": return true
            default: break
            }
            return false
        }

        override func end(_ element: String, _ text: String) {
            switch element {
            case "LatitudeDegrees": latitude = Double(text)
            case "LongitudeDegrees": longitude = Double(text)
            case "AltitudeMeters": height = Double(text)
            case "Name", "PointType", "Notes":
                if around == "CoursePoint" {
                    says[element] = text
                } else if around == "Course", element == "Name" {
                    line.name = text
                }
            case "Sport": if around == "Course" { line.kind = text }
            case "Trackpoint":
                if let point = draft.point(latitude: latitude, longitude: longitude, height: height) { line.add(point) }
            case "CoursePoint":
                if let point = draft.point(latitude: latitude, longitude: longitude) {
                    line.waypoints.append(Cue.waypoint(at: point, name: says["Name"] ?? "",
                                                       notes: [says["Notes"]].compactMap(\.self),
                                                       symbols: [says["PointType"]].compactMap(\.self)))
                }
            // `Courses` also holds `CourseNameRef`s, and activities stand in `Activities` or a multisport session.
            case "Course": courses.append(line)
            case "Activity": activities.append(line)
            default: break
            }
        }
    }
}
