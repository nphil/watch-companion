import Foundation
import Trails

/// What somebody wants to walk, read from their own words, typed or said: "an easy loop under 5 miles near Estes Park that
/// I haven't done". Read by rules, not by a language model: a number that is misread sends people on the wrong trail.
public struct TrailWish: Equatable, Sendable {
    public enum Place: Equatable, Sendable {
        /// The land on the map, near the person, or a place by its name.
        case shown, nearby, named(String)
    }

    public var place = Place.shown
    /// Metres, the way people walk it. Nil: any length.
    public var length: Range<Double>?
    public var onlyLoops = false
    public var onlyUnwalked = false
    public var withTracks = false
    /// Nil: any.
    public var grade: TrailGrade?

    /// Nil when the words are nothing but the name of a place: then it is an ordinary search.
    public init?(_ text: String, isImperial: Bool) {
        guard !Self.isName(text) else { return nil }
        let words = Self.plain(text), (place, name) = Self.place(in: words)
        // "Long Lake" says nothing about how long.
        let rest = (name.map { words.replacingCharacters(in: $0, with: "") } ?? words).lowercased()
        length = Self.length(in: rest, isImperial)
        onlyLoops = rest.contains(#/\b(loops?|circular|circuit|round[ -]trips?)\b/#)
        onlyUnwalked = rest.contains(#/\b(not (yet )?(walked|done|hiked)|haven'?t|never|new to me|something new|new trails?)\b/#)
        withTracks = rest.contains(#/\b(dirt|gravel|forest) roads?\b/#)
            && !rest.contains(#/\b(no|without|not on|avoid) (dirt|gravel|forest) roads?\b/#)
        grade = Self.grade(in: rest)
        // "Hikes near Boulder" wants all of them.
        let isHike = rest.contains(#/^\W*((find|show|give|me|some|any|all|good|nice|best|the|a) )*(hik|trail|walk)/#)
        if self == Self.nothing, !isHike || place == .shown { return nil }
        self.place = place
    }

    private init() {}
    private static let nothing = TrailWish()

    /// "Long Lake", "Loop Road": every word is written as one of a name.
    private static func isName(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace)
        return words.count > 1 && words.allSatisfy { word in
            word.first.map { $0.isUppercase || $0.isNumber } ?? false || ["of", "the", "and", "at"].contains(word)
        }
    }

    // MARK: Numbers

    /// Numbers as figures, and what they count as mi, km or h: "five and a half miles" is "5.5 mi", "6 miles or less" is
    /// "under 6 mi".
    private static func plain(_ text: String) -> String {
        var words = text.replacing("’", with: "'")
        words.replace(#/(?i)\b(?:an?|one) (hour|mile) and a half\b/#) { "1.5 \($0.1)" }
        words.replace(#/(?i)\b(half )?an? (hour|mile|kilometer|kilometre)\b/#) { "\($0.1 == nil ? "1" : "0.5") \($0.2)" }
        words.replace(#/(?i)\ba couple(?: of)?\b/#) { _ in "2" }
        let start = words.startIndex
        // "Three miles", but not "near Three Rivers".
        words.replace(#/\b[A-Za-z][a-z]+\b/#) { word in
            let isInside = word.0.first?.isUppercase == true && word.range.lowerBound != start
            return isInside ? String(word.0) : numbers[word.0.lowercased()] ?? String(word.0)
        }
        words.replace(#/(?i)(\d)(?: and a half|\s*½| 1/2)/#) { "\($0.1).5" }
        words.replace(#/(\d),(\d)(?!\d)/#) { "\($0.1).\($0.2)" }
        words.replace(#/(\d+(?:\.\d+)?)\s?\+/#) { "over \($0.1)" }
        words.replace(#/(?i)(\d+)[\s-]*min(?:ute)?s?\b/#) { "\((Double($0.1) ?? 0) / 60) h" }
        // A bare "k" is a kilometre, too.
        words.replace(#/(?i)(\d)[\s-]*(miles?|mi|kilometers?|kilometres?|kms?|k|hours?|hrs?|h)\b/#) { match in
            let unit = switch match.2.lowercased().prefix(1) {
            case "m": "mi"
            case "k": "km"
            default: "h"
            }
            return "\(match.1) \(unit)"
        }
        words.replace(#/(?i)(\d+(?:\.\d+)?) (mi|km|h),? (?:or (?:less|shorter|under)|max(?:imum)?|tops|at most)\b/#) {
            "under \($0.1) \($0.2)"
        }
        words.replace(#/(?i)(\d+(?:\.\d+)?) (mi|km|h),? (?:or (?:more|longer|over)|min(?:imum)?|at least)\b/#) {
            "over \($0.1) \($0.2)"
        }
        return words
    }

    private static let numbers = Dictionary(uniqueKeysWithValues: [
        "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen",
        "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty",
    ].enumerated().map { ($1, "\($0 + 1)") })

    // MARK: Length

    /// How far people get in an hour on a trail, the climbs included.
    private static let pace = 3200.0

    private static func length(in all: String, _ isImperial: Bool) -> Range<Double>? {
        func metres(_ number: Substring, _ unit: Substring) -> Double {
            (Double(number) ?? 0) * (unit == "mi" ? 1609.344 : unit == "km" ? 1000 : pace)
        }
        // How far away it may be is not how long.
        let words = all.replacing(#/(\d+(?:\.\d+)?) (mi|km|h)('s)?\s+(away|from|of|drive|driving|by car)\b/#, with: "")
        if let match = words.firstMatch(of: #/
            (\d+(?:\.\d+)?) (?:\s(?:mi|km|h))? \s* (?:to|-|–|and|or) \s* (\d+(?:\.\d+)?) \s (mi|km|h)\b
            /#) {
            let (low, high) = (metres(match.1, match.3), metres(match.2, match.3))
            if low < high { return low..<high * 1.001 }
        }
        if let match = words.firstMatch(of: #/
            \b (?: (under|less\sthan|below|shorter\sthan|up\sto|at\smost|max(?:imum)?(?:\sof)?|within
                    |not?\s(?:more|longer|over)(?:\sthan)?)
                 | (over|more\sthan|above|longer\sthan|at\sleast|min(?:imum)?(?:\sof)?
                    |not?\s(?:less|shorter|under)(?:\sthan)?) )
            \s+ (\d+(?:\.\d+)?) \s (mi|km|h)\b
            /#) {
            let edge = metres(match.3, match.4)
            if edge > 0 { return match.2 == nil ? 0..<edge * 1.001 : edge * 0.999..<Double.infinity }
        }
        if let match = words.firstMatch(of: #/(\d+(?:\.\d+)?) (mi|km|h)\b/#) {
            let about = metres(match.1, match.2)
            if about > 0 { return about * 0.75..<about * 1.25 }
        }
        if words.contains(#/\bhalf[ -]day\b/#) { return 3 * pace..<5 * pace }
        if words.contains(#/\b((all|full|whole)[ -]day|day[ -]hikes?)\b/#) { return 5 * pace..<9 * pace }
        // The edges of the shortest and of the long ones as the filter has them.
        let short = isImperial ? 3 * 1609.344 : 5000, long = isImperial ? 6 * 1609.344 : 10_000
        if words.contains(#/\bnot (too |so |very )?long\b/#) { return 0..<long }
        if words.contains(#/\bnot (too |so |very )?short\b/#) { return short..<Double.infinity }
        if words.contains(#/\b(short|quick|little)\b/#) { return 0..<short }
        return words.contains(#/\blong(er)?\b/#) ? long..<Double.infinity : nil
    }

    // MARK: How hard

    private static func grade(in words: String) -> TrailGrade? {
        if words.contains(#/\bnot (too |so |very )?(hard|steep|difficult|strenuous)\b/#) { return .easy }
        if words.contains(#/\bnot (too |so |very )?easy\b/#) { return .moderate }
        if words.contains(#/\b(very (hard|steep|difficult)|brutal|extreme)\b/#) { return .veryHard }
        if words.contains(#/\b(hard|steep|difficult|strenuous|challenging|tough)\b/#) { return .hard }
        if words.contains(#/\b(moderate|medium)\b/#) { return .moderate }
        return words.contains(#/\b(easy|gentle|flat|beginners?|kids?|relaxed)\b/#) ? .easy : nil
    }

    // MARK: Where

    /// Where to look, and which of the words are its name.
    private static func place(in words: String) -> (Place, Range<String.Index>?) {
        if words.contains(#/(?i)\b(near ?by|(near|around|close to|from|of) (here|home|me|us|my (place|location)))\b/#) {
            return (.nearby, nil)
        }
        let starts = words.matches(of: #/
            (?i) \b (?: near | around | in | at(?!\s(?:least|most|all)\b) | by | close\sto | outside(?:\sof)?
                      | (?:mi|km|h)\s(?:away\s)?(?:of|from) ) \s+ (?!\d) (?:the\s+)?
            /#).map(\.range.upperBound)
        // These say a place only before a name: "on Mount Evans", but "want to go on a hike".
            + words.matches(of: #/\b(?:[Oo]n|[Uu]p|[Tt]o|[Ff]rom)\s+(?:the\s+)?(?=\p{Lu})/#).map(\.range.upperBound)
        for start in starts {
            guard let name = words[start...].prefixMatch(of: #/
                (?!(?i:under|over|less|more|about|between|up\sto|i|we|my)\b) [\p{L}\d'.\-]+
                (?: \s+ (?! (?i:under|over|less|more|with|without|that|which|where|for|and|about|between|up\sto
                              |at\sleast|at\smost|no|not|today|tonight|tomorrow|this|next|on|in|near|i|we|my
                              |(?:mon|tues|wednes|thurs|fri|satur|sun)days?)\b
                          | (?:loops?|easy|moderate|hard|short|long|trails?|hikes?|walks?)\b
                          | \d+(?:\.\d+)?\s(?:mi|km|h)\b )
                    [\p{L}\d'.\-]+ )*
                /#) else { continue }
            let said = words[name.range].lowercased()
            if !noPlaces.contains(said), said.wholeMatch(of: #/(mon|tues|wednes|thurs|fri|satur|sun)days?/#) == nil {
                return (.named(String(name.0)), name.range)
            }
        }
        // "Bear Lake loop", "easy loops Boulder": names begin with a capital, but so does the first word of all.
        for run in words.matches(of: #/\p{Lu}[\p{L}'.\-]*(?:\s+\p{Lu}[\p{L}'.\-]*)*/#) {
            let isAlone = !run.0.contains(where: \.isWhitespace)
            if isAlone, run.range.lowerBound == words.startIndex || run.0 == "I" { continue }
            let said = run.0.lowercased()
            if said.contains(#/\b(easy|moderate|hard|short|long|loops?|(mon|tues|wednes|thurs|fri|satur|sun)days?)\b/#) { continue }
            return (.named(String(run.0)), run.range)
        }
        return (.shown, nil)
    }

    /// What people say after "in", "at" and "by", and what is nowhere on a map.
    private static let noPlaces: Set = [
        "morning", "afternoon", "evening", "night", "noon", "lunch", "sunset", "sunrise", "dawn", "dusk", "area", "region",
        "neighborhood", "woods", "mountains", "hills", "forest", "nature", "shade", "sun", "snow", "rain", "way", "end",
        "summer", "winter", "spring", "fall", "autumn", "half a day", "a day", "a few hours", "total", "length", "all", "myself",
        "car", "bus",
    ]
}
