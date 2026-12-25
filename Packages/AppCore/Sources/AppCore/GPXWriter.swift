import Foundation
import WatchData
import WatchLink

extension GPX {
    /// A route as a file that other apps read: one track with its heights, and the marked places. `creator`: the app's name.
    public static func data(of route: Route, creator: String) -> Data {
        var out = """
            <?xml version="1.0" encoding="UTF-8"?>
            <gpx version="1.1" creator="\(escaped(creator))" xmlns="http://www.topografix.com/GPX/1/1">
            <metadata><name>\(escaped(route.name))</name></metadata>

            """
        for place in route.waypoints {
            out += "<wpt \(position(place.latitude, place.longitude))><name>\(escaped(place.name))</name>"
            if let kind = place.kind { out += "<sym>\(symbol(kind))</sym>" }
            out += "</wpt>\n"
        }
        out += "<trk><name>\(escaped(route.name))</name>"
        if let type = types[route.sport] { out += "<type>\(type)</type>" }
        out += "<trkseg>\n"
        for point in route.points {
            out += "<trkpt \(position(point.latitude, point.longitude))>"
            if let height = point.height { out += "<ele>\(decimal(height, 1))</ele>" }
            out += "</trkpt>\n"
        }
        return Data((out + "</trkseg></trk>\n</gpx>\n").utf8)
    }

    private static let types: [Sport: String] = [
        .hiking: "hiking", .walking: "walking", .running: "running", .cycling: "cycling", .mountaineering: "mountaineering",
    ]

    /// The names that most apps have pictures for.
    private static func symbol(_ kind: Route.Waypoint.Kind) -> String {
        switch kind {
        case .straight: "Straight"
        case .slightLeft: "Slight Left"
        case .left: "Left"
        case .sharpLeft: "Sharp Left"
        case .slightRight: "Slight Right"
        case .right: "Right"
        case .sharpRight: "Sharp Right"
        case .turnBack: "U Turn"
        case .summit: "Summit"
        case .water: "Water Source"
        case .food: "Restaurant"
        case .shelter: "Shelter"
        case .camp: "Campground"
        case .danger: "Danger Area"
        }
    }

    /// Ten centimetres are close enough.
    private static func position(_ latitude: Double, _ longitude: Double) -> String {
        "lat=\"\(decimal(latitude, 6))\" lon=\"\(decimal(longitude, 6))\""
    }

    /// With a point, whatever the phone's language.
    private static func decimal(_ number: Double, _ digits: Int) -> String {
        number.formatted(.number.precision(.fractionLength(digits)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    private static func escaped(_ text: String) -> String {
        text.reduce(into: "") { out, sign in
            switch sign {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            // XML has no word for these.
            case let sign where sign.unicodeScalars.contains(where: { $0.value < 32 }): out += " "
            default: out.append(sign)
            }
        }
    }
}
