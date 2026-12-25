import Foundation

/// What a picture of a face shows, in the picture engine's words. What the phone has no reading of keeps a likely one, so
/// that a design is never judged by its gaps. Metres, degrees Celsius, minutes of the day.
public struct FaceData: Codable, Equatable, Sendable {
    public struct Sleep: Codable, Equatable, Sendable {
        public var from, to: Int
        public init(from: Int, to: Int) { (self.from, self.to) = (from, to) }
    }

    public struct Event: Codable, Equatable, Sendable {
        public var at: Int, name: String
        public init(at: Int, name: String) { (self.at, self.name) = (at, name) }
    }

    public struct Zone: Codable, Equatable, Sendable {
        public var name: String, offset: Int
        public init(_ city: FaceCity) { (name, offset) = (city.name, city.offset) }
    }

    /// A value of the home, for `home1` and its like.
    public struct Home: Codable, Hashable, Sendable {
        public var name, value: String
        public init(_ home: FaceHome) { (name, value) = (home.name, home.shown) }
    }

    public struct Units: Codable, Equatable, Sendable {
        var elevation, temperature, distance: String
        public init(isImperial: Bool, isFahrenheit: Bool) {
            (elevation, temperature, distance) = (isImperial ? "ft" : "m", isFahrenheit ? "F" : "C", isImperial ? "mi" : "km")
        }
    }

    /// 144 readings each, one every ten minutes from midnight, up to now.
    public struct History: Codable, Equatable, Sendable {
        public var pulse = likely(62, 9)
        public var energy = likely(70, 14)
        public var stress = likely(26, 12)
        public var pressure = likely(1017, 4)

        private static func likely(_ middle: Double, _ swing: Double) -> [Double] {
            (0..<144).map { slot in
                let at = Double(slot)
                let wave: Double = 0.6 * sin(at / 9) + 0.4 * sin(at / 23 + 1)
                return (middle + swing * wave).rounded()
            }
        }
    }

    public var pulse = 62
    public var energy = 81
    public var stress = 22
    public var steps = 2140
    public var floors = 3
    public var calories = 640
    public var distance = 1600.0
    public var stepGoal = 10_000
    public var recovery = 14
    public var battery = 100
    public var days = 24.0
    public var solar = 40
    public var altitude = 420.0
    public var climb = 95.0
    public var pressure = 1019
    public var pressureTrend = 1
    public var sunrise = 441
    public var sunset = 1040
    public var sleep = Sleep(from: 1350, to: 390)
    public var temperature = 12.0
    public var weather = "Cloudy"
    public var rain = 20
    public var wind = 5.0
    public var event: Event? = Event(at: 630, name: "Dentist")
    public var words = "Rain 2 PM"
    public var messages = 2
    public var alarms = 1
    /// Minutes from UTC.
    public var utcOffset = 0
    public var zone: Zone?
    public var units = Units(isImperial: false, isFahrenheit: false)
    public var history = History()

    public init() {}

    /// For the picture engine.
    public var source: String { (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "{}" }
}
