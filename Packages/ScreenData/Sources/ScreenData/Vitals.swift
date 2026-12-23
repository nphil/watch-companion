import Foundation
import WatchData
import WatchStore

public struct Vital: Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case restingHeart, variability, breathing, oxygen }

    public var kind: Kind
    public var value: Double
    /// Where the person's own values usually lie; nil while too little is known.
    public var usual: ClosedRange<Double>?
    /// The ends of the line the value stands on.
    public var scale: ClosedRange<Double>

    public var id: Kind { kind }

    init(_ kind: Kind, _ value: Double, usual: ClosedRange<Double>?) {
        (self.kind, self.value, self.usual) = (kind, value, usual)
        let ends: ClosedRange<Double> = switch kind {
        case .restingHeart: 40...64
        case .variability: 30...95
        case .breathing: 10...19
        case .oxygen: 88...100
        }
        let low = min(value, usual?.lowerBound ?? value), high = max(value, usual?.upperBound ?? value)
        let edge = (ends.upperBound - ends.lowerBound) * 0.12
        scale = min(ends.lowerBound, low - edge)...max(ends.upperBound, high + (kind == .oxygen ? 0 : edge))
    }

    /// 0 to 1 along the line.
    public func place(_ value: Double) -> Double {
        min(max((value - scale.lowerBound) / (scale.upperBound - scale.lowerBound), 0), 1)
    }
}

extension Pages {
    static let usualDays = 28

    /// The values of a day that has the night before it. Only what the watch measured.
    public func vitals(on day: Int) throws -> [Vital] {
        let local = LocalDay(daysSince1970: day)
        let record = try store.day(local), night = try night(on: day)
        var result: [Vital] = []
        if let value = record?.restingHeartRate {
            result.append(Vital(.restingHeart, Double(value), usual: try store.usualRange(.restingHeartRate, before: local)))
        }
        if let value = record?.hrv?.lastNight ?? night?.hrv {
            var usual: ClosedRange<Double>?
            if let low = record?.hrv?.baselineLow, let high = record?.hrv?.baselineHigh, low < high {
                usual = Double(low)...Double(high)
            }
            result.append(Vital(.variability, Double(value), usual: usual))
        }
        guard night?.averageRespiration != nil || night?.averageSpO2 != nil else { return result }
        let before = try (day - Self.usualDays..<day).compactMap { try self.night(on: $0) }
        if let value = night?.averageRespiration {
            result.append(Vital(.breathing, value, usual: Self.usual(before.compactMap(\.averageRespiration))))
        }
        if let value = night?.averageSpO2 {
            result.append(Vital(.oxygen, value, usual: Self.usual(before.compactMap(\.averageSpO2))))
        }
        return result
    }

    /// Without the lowest and highest tenth, as the store does it, and never a range without width.
    static func usual(_ values: [Double]) -> ClosedRange<Double>? {
        guard values.count >= 14 else { return nil }
        let ordered = values.sorted()
        func at(_ share: Double) -> Double {
            let place = share * Double(ordered.count - 1), low = Int(place)
            return ordered[low] + (ordered[min(low + 1, ordered.count - 1)] - ordered[low]) * (place - Double(low))
        }
        let low = at(0.1), high = at(0.9), least = (ordered.last! + ordered.first!) * 0.005
        return low - least...high + least
    }
}
