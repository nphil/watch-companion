import Foundation
import ScreenData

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
