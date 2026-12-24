import Foundation
import WatchLink

/// What a marked place or a turn hint of a file is called and what kind it is.
enum Cue {
    typealias Kind = Route.Waypoint.Kind

    static let turns: Set<Kind> = [.straight, .slightLeft, .left, .sharpLeft, .slightRight, .right, .sharpRight, .turnBack]

    /// `symbols` say the kind outright (a point type, a symbol); `name` and `notes` may say it in words.
    static func waypoint(at point: Route.Point, name: String, notes: [String] = [], symbols: [String] = []) -> Route.Waypoint {
        let name = line(name), notes = notes.map(line).filter { !$0.isEmpty }
        let texts = [name] + notes
        let named = texts.lazy.compactMap(word).first, said = texts.lazy.compactMap(phrase).first
        // A bare "Right" beside "Keep right" says less than the sentence does.
        let turned = named.map(turns.contains) == true && said.map(turns.contains) == true ? said : nil
        let kind = symbols.lazy.compactMap(word).first ?? turned ?? named ?? said
        return Route.Waypoint(name: telling(name, notes), latitude: point.latitude, longitude: point.longitude, kind: kind)
    }

    /// Trimmed, on one line and not endless.
    static func line(_ text: String) -> String {
        guard !text.isEmpty else { return "" }
        let start = text.prefix(1000)
        return String(start.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(200))
    }

    /// The text that says most: a street or place rather than "Left".
    private static func telling(_ name: String, _ notes: [String]) -> String {
        // A description of several sentences or of HTML is no name.
        let short = notes.filter { $0.count <= 100 && !$0.contains("<") }
        if !name.isEmpty, !isBare(name) {
            // Some formats cut the name off after a few signs and give the whole of it beside.
            return short.first { $0.count > name.count && $0.hasPrefix(name) } ?? name
        }
        return short.first { !isBare($0) } ?? (name.isEmpty ? short.first ?? "" : name)
    }

    private static let words: [String: Kind?] = [
        "straight": .straight, "continue": .straight, "gostraight": .straight, "continuestraight": .straight,
        "slightleft": .slightLeft, "bearleft": .slightLeft, "keepleft": .slightLeft, "leftfork": .slightLeft,
        "left": .left, "turnleft": .left, "sharpleft": .sharpLeft, "turnsharpleft": .sharpLeft,
        "slightright": .slightRight, "bearright": .slightRight, "keepright": .slightRight, "rightfork": .slightRight,
        "right": .right, "turnright": .right, "sharpright": .sharpRight, "turnsharpright": .sharpRight,
        "uturn": .turnBack, "turnaround": .turnBack,
        "summit": .summit, "peak": .summit,
        "water": .water, "drinkingwater": .water, "watersource": .water, "waterpoint": .water,
        "food": .food, "restaurant": .food, "fastfood": .food,
        "shelter": .shelter, "camp": .camp, "campground": .camp, "campsite": .camp,
        "danger": .danger, "dangerarea": .danger, "hazard": .danger, "caution": .danger, "obstacle": .danger,
        "skullandcrossbones": .danger,
        // Says nothing, and so is no name either.
        "generic": nil,
    ]

    private static func key(_ text: String) -> String? {
        guard !text.isEmpty, text.utf8.count <= 40 else { return nil }
        return String(text.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    private static func isBare(_ text: String) -> Bool {
        key(text).map { words.index(forKey: $0) != nil } ?? false
    }

    /// The kind a text is the word for.
    private static func word(_ text: String) -> Kind? {
        key(text).flatMap { words[$0] ?? nil }
    }

    private static let phrases: [(String, Kind)] = [
        (" u turn", .turnBack), (" uturn", .turnBack),
        ("sharp left", .sharpLeft), ("sharp right", .sharpRight),
        ("slight left", .slightLeft), ("slightly left", .slightLeft), ("bear left", .slightLeft),
        ("keep left", .slightLeft), ("veer left", .slightLeft),
        ("slight right", .slightRight), ("slightly right", .slightRight), ("bear right", .slightRight),
        ("keep right", .slightRight), ("veer right", .slightRight),
        ("turn left", .left), (" left onto ", .left), ("turn right", .right), (" right onto ", .right),
        ("continue straight", .straight), ("go straight", .straight), ("head straight", .straight),
        ("continue onto ", .straight),
    ]

    /// The kind a cue in English asks for: the first thing it says.
    private static func phrase(_ text: String) -> Kind? {
        let text = " " + text.lowercased().replacing("-", with: " ") + " "
        var first: (at: String.Index, kind: Kind)?
        for (words, kind) in phrases {
            guard let found = text.range(of: words) else { continue }
            if first.map({ found.lowerBound < $0.at }) ?? true { first = (found.lowerBound, kind) }
        }
        return first?.kind
    }
}
