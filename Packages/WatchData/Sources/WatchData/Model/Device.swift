import Foundation

/// A reading of the watch's solar cell. The scale of `level` is not confirmed (probably percent).
public struct SolarReading: Equatable, Sendable {
    public var time: Date
    public var level: Int
    /// The watch's code; meaning unknown.
    public var status: Int?
}

/// The watch's own battery, probably percent.
public struct BatteryReading: Equatable, Sendable {
    public var time: Date
    public var level: Double
}

public enum FileKind: Equatable, Hashable, Sendable {
    case activity, monitoring, sleep, heartRateVariability, metrics, changelog
    /// Holds solar readings (likely the meaning of this type).
    case solar
    case other(Int)

    public init(type: Int) {
        switch type {
        case 4: self = .activity
        case 15, 28, 32: self = .monitoring
        case 41: self = .changelog
        case 44: self = .metrics
        case 49: self = .sleep
        case 58: self = .solar
        case 68: self = .heartRateVariability
        default: self = .other(type)
        }
    }
}

/// Enough to recognise a file that was already imported.
public struct FileIdentity: Hashable, Sendable {
    public var type: Int?
    public var manufacturer: Int?
    public var product: Int?
    public var serial: Int?
    public var number: Int?
    public var created: Date?
    public var byteCount: Int
    public var checksums: [UInt16]
}
