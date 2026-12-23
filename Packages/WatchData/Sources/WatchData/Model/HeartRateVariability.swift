import Foundation

public enum HRVStatus: Int, Sendable {
    case none = 0, poor, low, unbalanced, balanced
}

/// All values in milliseconds.
public struct HRVSummary: Equatable, Sendable {
    public var time: Date
    public var weeklyAverage: Double?
    public var lastNightAverage: Double?
    public var lastNightFiveMinuteHigh: Double?
    public var baselineLowUpper: Double?
    public var baselineBalancedLower: Double?
    public var baselineBalancedUpper: Double?
    public var status: HRVStatus?

    public init(time: Date, weeklyAverage: Double? = nil, lastNightAverage: Double? = nil,
                lastNightFiveMinuteHigh: Double? = nil, baselineLowUpper: Double? = nil,
                baselineBalancedLower: Double? = nil, baselineBalancedUpper: Double? = nil, status: HRVStatus? = nil) {
        self.time = time
        self.weeklyAverage = weeklyAverage
        self.lastNightAverage = lastNightAverage
        self.lastNightFiveMinuteHigh = lastNightFiveMinuteHigh
        self.baselineLowUpper = baselineLowUpper
        self.baselineBalancedLower = baselineBalancedLower
        self.baselineBalancedUpper = baselineBalancedUpper
        self.status = status
    }
}

/// Heart rate variability through the night.
public struct HeartRateVariability: Equatable, Sendable {
    /// Milliseconds.
    public var values: [Sample<Double>] = []
    public var summary: HRVSummary?

    public init() {}
}
