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

    public init(time: Date, latitude: Double? = nil, longitude: Double? = nil, altitude: Double? = nil,
                distance: Double? = nil, speed: Double? = nil, heartRate: Int? = nil, cadence: Int? = nil,
                temperature: Int? = nil, power: Int? = nil) {
        (self.time, self.latitude, self.longitude, self.altitude) = (time, latitude, longitude, altitude)
        (self.distance, self.speed, self.heartRate, self.cadence) = (distance, speed, heartRate, cadence)
        (self.temperature, self.power) = (temperature, power)
    }
}

/// The recorded points of an activity, one array per quantity, in fixed-point units to stay small: whole seconds,
/// 2^31 steps to half a circle, fifths of a metre, centimetres and millimetres a second.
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

    public func time(at i: Int) -> Date { Date(timeIntervalSince1970: Double(times[i])) }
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

    public mutating func reserveCapacity(_ count: Int) {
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

    public mutating func append(_ point: TrackPoint) {
        func semicircles(_ degrees: Double?) -> Int32 {
            degrees.map { Int32(clamping: Int(($0 * (2_147_483_648 / 180)).rounded())) } ?? .max
        }
        func units(_ value: Double?, _ scale: Double) -> UInt32 {
            value.map { UInt32(clamping: Int(($0 * scale).rounded())) } ?? .max
        }
        times.append(UInt32(clamping: Int(point.time.timeIntervalSince1970)))
        latitudes.append(semicircles(point.latitude))
        longitudes.append(semicircles(point.longitude))
        altitudes.append(units(point.altitude.map { $0 + 500 }, 5))
        distances.append(units(point.distance, 100))
        speeds.append(units(point.speed, 1000))
        heartRates.append(point.heartRate.map { UInt8(clamping: $0) } ?? .max)
        cadences.append(point.cadence.map { UInt8(clamping: $0) } ?? .max)
        temperatures.append(point.temperature.map { Int8(clamping: $0) } ?? .max)
        powers.append(point.power.map { UInt16(clamping: $0) } ?? .max)
    }
}
