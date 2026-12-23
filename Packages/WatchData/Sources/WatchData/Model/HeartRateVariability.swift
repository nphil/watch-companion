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
}

/// Heart rate variability through the night. Not yet checked against a real file.
public struct HeartRateVariability: Equatable, Sendable {
    /// Milliseconds.
    public var values: [Sample<Double>] = []
    public var summary: HRVSummary?

    public init() {}
}
