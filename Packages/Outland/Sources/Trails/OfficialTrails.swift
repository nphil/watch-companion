import Foundation
import Outland

/// The trails of the U.S. agencies, for what the open map lacks: USGS National Digital Trails, which puts those of the
/// Forest Service, the Park Service, the states and others into one set of fields. Public domain, credit wanted.
enum OfficialTrails {
    static let credit = "Official trails of U.S. agencies: USGS National Digital Trails, U.S. Geological Survey"

    /// Asked for by squares of this zoom level, about 30 km wide: one is some hundred kB of JSON that comes within a second,
    /// and it can be kept.
    static let zoom = 10

    private static let service = "https://partnerships.nationalmap.gov/arcgis/rest/services/USGSTrails/MapServer/0/query"

    /// South, west, north, east of where there is anything to ask for: the 48 states, Alaska, Hawaii, Puerto Rico.
    private static let country: [(Double, Double, Double, Double)] = [
        (24.4, -125, 49.4, -66.9), (51, -180, 71.5, -129.9), (18.8, -160.3, 22.3, -154.7), (17.8, -67.4, 18.6, -65.1),
    ]

    /// The squares that hold `area`, which is a rectangle of the open map. None outside the United States.
    static func squares(covering area: Rectangle) -> [Tile] {
        let finer = area.z - zoom
        let columns = area.x >> finer...(area.x + area.width - 1) >> finer
        let rows = area.y >> finer...(area.y + area.height - 1) >> finer
        return rows.flatMap { y in columns.map { Tile(z: zoom, x: $0, y: y) } }.filter { square in
            let (north, west, south, east) = bounds(of: square)
            return country.contains { south < $0.2 && north > $0.0 && west < $0.3 && east > $0.1 }
        }
    }

    private static func bounds(of square: Tile) -> (north: Double, west: Double, south: Double, east: Double) {
        let edge = OpenMap.edge * Double(1 << (OpenMap.zoom - square.z))
        let low = MapPlace(Point(Double(square.x), Double(square.y)) * edge)
        let high = MapPlace(Point(Double(square.x + 1), Double(square.y + 1)) * edge)
        return (low.latitude, low.longitude, high.latitude, high.longitude)
    }

    // MARK: Asking

    private struct Answer: Codable {
        struct Feature: Codable {
            struct Fields: Codable {
                var objectid: Int
                var name: String?, trailnumber: String?, sourceoriginator: String?, routetype: String?
            }
            struct Shape: Codable { var paths: [[[Double]]] }

            var attributes: Fields
            var geometry: Shape?
        }

        var features: [Feature]
        var exceededTransferLimit: Bool?
    }

    private static func address(of square: Tile, after count: Int) -> String {
        let (north, west, south, east) = bounds(of: square)
        var address = URLComponents(string: service)!
        address.queryItems = [
            // Water and snow are not for walking on, and a trail without a name is of no use here.
            ("where", "name IS NOT NULL AND (trailtype IS NULL OR trailtype = 'Terra Trail')"),
            ("geometry", String(format: "%.5f,%.5f,%.5f,%.5f", west, south, east, north)),
            ("geometryType", "esriGeometryEnvelope"), ("inSR", "4326"), ("spatialRel", "esriSpatialRelIntersects"),
            ("outFields", "objectid,name,trailnumber,sourceoriginator,routetype"), ("outSR", "4326"),
            // About a metre, and no point that is nearer than 2 m to the line without it.
            ("geometryPrecision", "5"), ("maxAllowableOffset", "0.00002"),
            ("orderByFields", "objectid"), ("resultOffset", "\(count)"), ("f", "json"),
        ].map { URLQueryItem(name: $0.0, value: $0.1) }
        return address.url!.absoluteString
    }

    /// All there is in one square, as one answer. The server gives 2000 pieces at a time.
    static func answer(of square: Tile, over download: Download) async throws -> [UInt8] {
        var features: [Answer.Feature] = []
        for _ in 0..<10 {
            let bytes = try await download.get(address(of: square, after: features.count))
            // What the server says when something is wrong has no features.
            guard let answer = try? JSONDecoder().decode(Answer.self, from: Data(bytes)) else { break }
            features += answer.features
            if answer.exceededTransferLimit != true || answer.features.isEmpty {
                return [UInt8](try JSONEncoder().encode(Answer(features: features)))
            }
        }
        throw AreaError.unreachable
    }

    /// The pieces in an answer, each with the number the service knows it by: it is in every square it touches.
    static func pieces(_ bytes: [UInt8]) throws -> [(id: Int, way: NamedWays.Way)] {
        try JSONDecoder().decode(Answer.self, from: Data(bytes)).features.compactMap { feature in
            let fields = feature.attributes
            guard let name = fields.name.flatMap({ Self.name($0, number: fields.trailnumber) }), let shape = feature.geometry else { return nil }
            let lines = shape.paths.map { path in
                path.compactMap { $0.count > 1 ? MapPlace(latitude: $0[1], longitude: $0[0]).point : nil }
            }
            return (fields.objectid, NamedWays.Way(name: name, kind: fields.routetype == "Road" ? .track : .path, lines: lines,
                                                   publisher: publisher(fields.sourceoriginator)))
        }
    }

    // MARK: Names

    private static let longForms = [
        "tr": "Trail", "trl": "Trail", "mtn": "Mountain", "rd": "Road", "ck": "Creek", "crk": "Creek", "hwy": "Highway", "lp": "Loop",
    ]
    /// Short for this only where they are not the first word: there they may be somebody's name.
    private static let laterForms = ["br": "Branch", "conn": "Connector"]
    private static let initials: Set = [
        "ada", "anst", "atv", "ccc", "cdt", "fs", "ii", "iii", "iv", "nht", "nrt", "nst", "ohv", "orv", "pct", "usfs", "ymca",
    ]
    private static let small: Set = ["a", "an", "and", "at", "by", "for", "in", "of", "on", "the", "to"]
    /// Words that name no trail by themselves.
    private static let empty: Set = [
        "fdr", "fr", "fs", "ft", "na", "name", "nfsr", "nfst", "no", "none", "noname", "number", "rd", "road", "tr", "trail", "trl",
        "unknown", "unnamed",
    ]

    /// A name as a trail sign would have it: "SMITH MTN TR #12" is "Smith Mountain Trail". Nil when it names nothing.
    static func name(_ given: String, number: String? = nil) -> String? {
        var words = given.split(whereSeparator: \.isWhitespace).map(String.init)
        func isNumber(_ word: String) -> Bool { word.hasPrefix("#") || word == number }
        while words.count > 1, isNumber(words[words.count - 1]) { words.removeLast() }
        while words.count > 1, isNumber(words[0]) { words.removeFirst() }
        // How it was built in parts is of no use to a walker.
        if let last = words.lastIndex(where: { $0.lowercased() == "phase" }), last > 0, words.count - last <= 2 { words.removeSubrange(last...) }
        let shouts = !given.contains(where: \.isLowercase)
        var parts = words.joined(separator: " ").components(separatedBy: " - ").map { part -> String in
            let words = part.split(separator: " ").map(String.init)
            return words.enumerated().map { index, word in
                let bare = word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                if let long = longForms[bare] ?? (index > 0 ? laterForms[bare] : nil) { return long }
                if bare == "mt", index == 0, words.count > 1 { return "Mount" }
                return shouts ? signed(word, isFirst: index == 0, isLast: index == words.count - 1) : word
            }.joined(separator: " ")
        }
        // A trail that runs on a road is often written with both: the sign on the trail says its own name.
        let own = parts.filter { !$0.hasSuffix(" Road") }
        if !own.isEmpty { parts = own }
        let name = parts.joined(separator: " - ")
        // Some publishers file their ways for boats and snowmobiles with those for walking.
        let lower = name.lowercased()
        guard !["blueway", "kayak", "paddl", "canoe trail", "water trail", "snowmobile"].contains(where: lower.contains) else { return nil }
        let says = lower.split { !$0.isLetter && !$0.isNumber }
        guard says.contains(where: { !empty.contains(String($0)) && !$0.contains(where: \.isNumber) && $0.count > 1 }) else { return nil }
        return name
    }

    /// One word of a name that is written in capitals only.
    private static func signed(_ word: String, isFirst: Bool, isLast: Bool) -> String {
        let lower = word.lowercased()
        if initials.contains(lower) || word.contains(where: \.isNumber) || (isFirst && lower == "at") { return word.uppercased() }
        if !isFirst, !isLast, small.contains(lower) { return lower }
        var result = "", capital = true
        for letter in lower {
            result += capital ? letter.uppercased() : String(letter)
            // "O'Neal", not "Sam'S"; "McClure".
            capital = letter == "-" || letter == "/" || letter == "(" || (letter == "'" && result.count == 2) || (result == "Mc")
        }
        return result
    }

    // MARK: Who publishes it

    private static let states = [
        "Alabama", "Alaska", "Arizona", "Arkansas", "California", "Colorado", "Connecticut", "Delaware", "Florida", "Georgia", "Hawaii",
        "Idaho", "Illinois", "Indiana", "Iowa", "Kansas", "Kentucky", "Louisiana", "Maine", "Maryland", "Massachusetts", "Michigan",
        "Minnesota", "Mississippi", "Missouri", "Montana", "Nebraska", "Nevada", "New Hampshire", "New Jersey", "New Mexico", "New York",
        "North Carolina", "North Dakota", "Ohio", "Oklahoma", "Oregon", "Pennsylvania", "Rhode Island", "South Carolina", "South Dakota",
        "Tennessee", "Texas", "Utah", "Vermont", "Virginia", "Washington", "West Virginia", "Wisconsin", "Wyoming",
    ]
    /// Words in the names of those who are no state, whatever their name begins with.
    private static let others = ["alliance", "association", "authority", "city", "coalition", "conservancy", "county"]

    /// Who says that the trail is there, short enough for a line under its name.
    static func publisher(_ given: String?) -> String {
        let name = (given ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " "), lower = name.lowercased()
        if name.isEmpty { return "U.S. Geological Survey" }
        if lower.contains("forest service") { return "U.S. Forest Service" }
        if lower.contains("national park service") { return "National Park Service" }
        if !others.contains(where: lower.contains) {
            let long = name.replacingOccurrences(of: "NC ", with: "North Carolina ").replacingOccurrences(of: "MassGIS", with: "Massachusetts")
            if let state = states.first(where: long.hasPrefix) { return "State of \(state)" }
        }
        return name.contains(where: \.isLowercase) ? name : name.capitalized
    }
}
