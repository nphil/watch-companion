import Foundation

/// A reading of the watch's solar cell, on the watch's own scale.
public struct SolarReading: Equatable, Sendable {
    public var time: Date
    public var level: Int
    /// The watch's code; meaning unknown.
    public var status: Int?

    public init(time: Date, level: Int, status: Int? = nil) {
        self.time = time
        self.level = level
        self.status = status
    }
}

/// The watch's own battery, percent.
public struct BatteryReading: Equatable, Sendable {
    public var time: Date
    public var level: Double

    public init(time: Date, level: Double) {
        self.time = time
        self.level = level
    }
}
