import AppCore
import Foundation
import ScreenData
import Trails

/// The lengths to choose from, in round numbers of the person's own unit.
enum TrailLength: Int, CaseIterable, Identifiable {
    case any, short, middle, long, longest

    var id: Int { rawValue }

    /// Nil for any.
    func metres(_ words: Words) -> Range<Double>? {
        let edges = Self.edges(words), unit = words.isImperial ? 1609.344 : 1000
        guard self != .any else { return nil }
        let first = rawValue - 1
        return (first == 0 ? 0 : edges[first - 1] * unit)..<(first == edges.count ? .infinity : edges[first] * unit)
    }

    func title(_ words: Words) -> String {
        let edges = Self.edges(words).map { words.number($0) }, unit = words.isImperial ? "mi" : "km"
        return switch self {
        case .any: "Any length"
        case .short: "Under \(edges[0]) \(unit)"
        case .middle: "\(edges[0]) to \(edges[1]) \(unit)"
        case .long: "\(edges[1]) to \(edges[2]) \(unit)"
        case .longest: "Over \(edges[2]) \(unit)"
        }
    }

    private static func edges(_ words: Words) -> [Double] { words.isImperial ? [3, 6, 12] : [5, 10, 20] }
}

extension Words {
    /// "Under 5 mi", "4 to 6 mi", "Over 8 mi".
    func lengths(_ range: Range<Double>) -> String {
        let metres = isImperial ? 1609.344 : 1000, unit = isImperial ? "mi" : "km"
        func edge(_ value: Double) -> String {
            let value = value / metres, whole = value.rounded()
            return abs(value - whole) < 0.06 ? number(whole) : number(value, places: 1)
        }
        if range.lowerBound <= 0 { return "Under \(edge(range.upperBound)) \(unit)" }
        if range.upperBound == .infinity { return "Over \(edge(range.lowerBound)) \(unit)" }
        return "\(edge(range.lowerBound)) to \(edge(range.upperBound)) \(unit)"
    }
}

extension TrailGrade {
    var title: String {
        switch self {
        case .easy: "Easy"
        case .moderate: "Moderate"
        case .hard: "Hard"
        case .veryHard: "Very hard"
        }
    }
}

extension TrailWish {
    /// What was understood, in the words of the filters: "Loops, Easy, Under 5 mi, Not walked".
    func title(_ words: Words) -> String {
        let asked = [onlyLoops ? "Loops" : nil, grade?.title, length.map(words.lengths), onlyUnwalked ? "Not walked" : nil,
                     withTracks ? "Dirt roads" : nil].compactMap(\.self)
        return asked.isEmpty ? "All trails" : asked.joined(separator: ", ")
    }

    var placeTitle: String {
        switch place {
        case .shown: "Here"
        case .nearby: "Near me"
        case .named(let name): name.prefix(1).uppercased() + name.dropFirst()
        }
    }
}
