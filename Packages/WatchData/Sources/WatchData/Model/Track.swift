import Foundation

public struct TrackPoint: Equatable, Sendable {
    public var time: Date
    /// Degrees.
    public var latitude: Double?
    public var longitude: Double?
    /// Metres.
    public var altitude: Double?
    public var distance: Double?
    /// Metres per second.
    public var speed: Double?
    public var heartRate: Int?
    /// Turns a minute.
    public var cadence: Int?
    /// Degrees Celsius.
    public var temperature: Int?
    /// Watts.
    public var power: Int?
}

/// The recorded points of an activity, one array per quantity, in the watch's own units to stay small.
public struct Track: Equatable, Sendable {
    private var times: [UInt32] = []
    private var latitudes: [Int32] = []
    private var longitudes: [Int32] = []
    private var altitudes: [UInt32] = []
    private var distances: [UInt32] = []
    private var speeds: [UInt32] = []
    private var heartRates: [UInt8] = []
    private var cadences: [UInt8] = []
    private var temperatures: [Int8] = []
    private var powers: [UInt16] = []

    public init() {}

    public var count: Int { times.count }
    public var isEmpty: Bool { times.isEmpty }

    public func time(at i: Int) -> Date { Date(timeIntervalSince1970: WatchTime.unixEpochOffset + Double(times[i])) }
    public func latitude(at i: Int) -> Double? { Self.degrees(latitudes[i]) }
    public func longitude(at i: Int) -> Double? { Self.degrees(longitudes[i]) }
    public func altitude(at i: Int) -> Double? { altitudes[i] == .max ? nil : Double(altitudes[i]) / 5 - 500 }
    public func distance(at i: Int) -> Double? { distances[i] == .max ? nil : Double(distances[i]) / 100 }
    public func speed(at i: Int) -> Double? { speeds[i] == .max ? nil : Double(speeds[i]) / 1000 }
    public func heartRate(at i: Int) -> Int? { heartRates[i] == .max ? nil : Int(heartRates[i]) }
    public func cadence(at i: Int) -> Int? { cadences[i] == .max ? nil : Int(cadences[i]) }
    public func temperature(at i: Int) -> Int? { temperatures[i] == .max ? nil : Int(temperatures[i]) }
    public func power(at i: Int) -> Int? { powers[i] == .max ? nil : Int(powers[i]) }

    public subscript(i: Int) -> TrackPoint {
        TrackPoint(
            time: time(at: i), latitude: latitude(at: i), longitude: longitude(at: i), altitude: altitude(at: i),
            distance: distance(at: i), speed: speed(at: i), heartRate: heartRate(at: i), cadence: cadence(at: i),
            temperature: temperature(at: i), power: power(at: i))
    }

    private static func degrees(_ semicircles: Int32) -> Double? {
        semicircles == .max ? nil : Double(semicircles) * (180 / 2_147_483_648)
    }

    mutating func reserveCapacity(_ count: Int) {
        times.reserveCapacity(count)
        latitudes.reserveCapacity(count)
        longitudes.reserveCapacity(count)
        altitudes.reserveCapacity(count)
        distances.reserveCapacity(count)
        speeds.reserveCapacity(count)
        heartRates.reserveCapacity(count)
        cadences.reserveCapacity(count)
        temperatures.reserveCapacity(count)
        powers.reserveCapacity(count)
    }

    /// Adds a recorded point. Older files write altitude and speed in fields 2 and 6, newer ones in 78 and 73.
    mutating func append(_ message: FitMessage, time: UInt32) {
        times.append(time)
        latitudes.append(message.integer(0).map { Int32(truncatingIfNeeded: $0) } ?? .max)
        longitudes.append(message.integer(1).map { Int32(truncatingIfNeeded: $0) } ?? .max)
        altitudes.append((message.integer(78) ?? message.integer(2)).map { UInt32(truncatingIfNeeded: $0) } ?? .max)
        distances.append(message.integer(5).map { UInt32(truncatingIfNeeded: $0) } ?? .max)
        speeds.append((message.integer(73) ?? message.integer(6)).map { UInt32(truncatingIfNeeded: $0) } ?? .max)
        heartRates.append(message.integer(3).map { UInt8(truncatingIfNeeded: $0) } ?? .max)
        cadences.append(message.integer(4).map { UInt8(truncatingIfNeeded: $0) } ?? .max)
        temperatures.append(message.integer(13).map { Int8(truncatingIfNeeded: $0) } ?? .max)
        powers.append(message.integer(7).map { UInt16(truncatingIfNeeded: $0) } ?? .max)
    }
}
