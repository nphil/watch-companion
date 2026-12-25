import Foundation

/// Whether the newest values differ from the usual by more than chance.
///
/// The rule: the average of the newest values must lie further from the median of the year before than twice the
/// spread such averages have there (the spread of rolling averages of as many values, never less than that of single
/// days shrunk by the square root of their number), widened a little while that year holds little, and at least
/// the measure's smallest step. Spreads are median deviations, so that a few wild days widen nothing.
struct Change: Equatable {
    var usual: Double
    /// How far from the usual a difference stops being chance.
    var reach: Double
    var isReal: Bool

    /// Neither list is empty; `before` is oldest first.
    init(recent: [Double], before: [Double], floor: Double) {
        usual = Self.quantile(before.sorted(), 0.5)
        let n = recent.count, m = before.count
        let single = Self.spread(before)
        var usualSpread = single / Double(n).squareRoot()
        if m >= 2 * n {
            var sum = before[0..<n].reduce(0, +), averages = [sum / Double(n)]
            averages.reserveCapacity(m - n + 1)
            for i in n..<m {
                sum += before[i] - before[i - n]
                averages.append(sum / Double(n))
            }
            usualSpread = max(usualSpread, Self.spread(averages))
        }
        // The usual value itself is less sure the fewer days it is the middle of.
        let unsure = (usualSpread * usualSpread + 1.57 * single * single / Double(m)).squareRoot()
        let value = recent.reduce(0, +) / Double(n)
        reach = max(floor, 2 * unsure)
        isReal = abs(value - usual) > reach
    }

    /// The median deviation from the median, scaled to what a standard deviation would be; the mean deviation where
    /// more than half of the values are the same.
    static func spread(_ values: [Double]) -> Double {
        let middle = quantile(values.sorted(), 0.5)
        let away = values.map { abs($0 - middle) }.sorted()
        let median = quantile(away, 0.5)
        return median > 0 ? 1.4826 * median : 1.2533 * away.reduce(0, +) / Double(away.count)
    }

    /// `ordered` is sorted and not empty.
    static func quantile(_ ordered: [Double], _ share: Double) -> Double {
        let place = share * Double(ordered.count - 1), low = Int(place)
        return ordered[low] + (ordered[min(low + 1, ordered.count - 1)] - ordered[low]) * (place - Double(low))
    }
}
