import Foundation

/// The weather of the next days at one place, hour by hour.
public struct Forecast: Codable, Equatable, Sendable {
    public enum Sky: String, Codable, CaseIterable, Sendable {
        // From the best to the worst to walk in.
        case clear, someClouds, cloudy, wind, fog, rain, snow, ice, storm
    }

    public struct Hour: Codable, Equatable, Sendable {
        public var start: Date
        public var celsius: Double
        /// The chance of rain or snow, 0 to 1.
        public var wet: Double
        /// Metres a second.
        public var wind: Double
        public var sky: Sky

        public init(start: Date, celsius: Double, wet: Double, wind: Double, sky: Sky) {
            (self.start, self.celsius, self.wet, self.wind, self.sky) = (start, celsius, wet, wind, sky)
        }

        public var end: Date { start + 3600 }
    }

    /// What the weather service warns of there, in its own words.
    public struct Warning: Codable, Equatable, Identifiable, Sendable {
        public var id: String
        /// "Winter Storm Warning".
        public var title: String
        public var text: String
        /// It can kill, not only annoy.
        public var isSevere: Bool
        public var from: Date
        public var until: Date

        public init(id: String, title: String, text: String, isSevere: Bool, from: Date, until: Date) {
            (self.id, self.title, self.text, self.isSevere, self.from, self.until) = (id, title, text, isSevere, from, until)
        }
    }

    public var hours: [Hour]
    /// The worst first.
    public var warnings: [Warning]
    /// The place's own clock, like "America/Denver".
    public var timeZone: String
    /// When it was fetched.
    public var asOf: Date

    public init(hours: [Hour], warnings: [Warning], timeZone: String, asOf: Date) {
        (self.hours, self.warnings, self.timeZone, self.asOf) = (hours, warnings, timeZone, asOf)
    }
}

public protocol ForecastSource: Sendable {
    /// Nil where it knows no weather. Throws when it cannot be reached.
    func forecast(latitude: Double, longitude: Double) async throws -> Forecast?
}

/// A walk of a certain length on one day: when to set off, and what one gets then.
public struct WalkDay: Equatable, Sendable {
    /// Sunrise to sunset.
    public let light: ClosedRange<Date>
    /// Those of the day, in order, and one more on both sides, so that a line through them has no ends.
    public let hours: [Forecast.Hour]
    /// Seconds.
    public let length: Double
    /// Nobody sets off before now.
    private let earliest: Date

    /// What one gets on the way.
    public struct Weather: Equatable, Sendable {
        public var celsius: ClosedRange<Double>
        /// The highest chance of rain or snow.
        public var wet: Double
        /// The strongest wind, metres a second.
        public var wind: Double
        /// The worst of it.
        public var sky: Forecast.Sky
    }

    public init(light: ClosedRange<Date>, hours: [Forecast.Hour], length: Double, notBefore now: Date = .distantPast) {
        (self.light, self.length) = (light, max(length, 0))
        earliest = now
        self.hours = hours.filter {
            $0.end > light.lowerBound - Self.margin - 3600 && $0.start < light.upperBound + Self.margin + 3600
        }
    }

    /// So much of the dark before and after is still part of the day.
    public static let margin = 3600.0
    /// Seconds between two times one can set off at.
    public static let step = 900.0

    /// From an hour before the sun rises to an hour after it sets.
    public var span: ClosedRange<Date> { light.lowerBound - Self.margin...light.upperBound + Self.margin }

    private var latest: Date { max(span.lowerBound, span.upperBound - length) }
    /// It is too late for the walk.
    public var isOver: Bool { earliest > latest }
    /// The times one can set off at: the whole walk lies on the day. A walk that is longer than that starts with it.
    public var starts: ClosedRange<Date> { min(max(span.lowerBound, earliest), latest)...latest }

    /// The nearest time one can set off at.
    public func start(near date: Date) -> Date {
        let steps = (date.timeIntervalSinceReferenceDate / Self.step).rounded() * Self.step
        return min(max(Date(timeIntervalSinceReferenceDate: steps), starts.lowerBound), starts.upperBound)
    }

    /// Nil when nothing is known about those hours.
    public func weather(from start: Date) -> Weather? {
        let end = start + max(length, 1), there = hours.filter { $0.end > start && $0.start < end }
        guard let low = there.map(\.celsius).min(), let high = there.map(\.celsius).max() else { return nil }
        let order = Forecast.Sky.allCases
        return Weather(celsius: low...high, wet: there.map(\.wet).max() ?? 0, wind: there.map(\.wind).max() ?? 0,
                       sky: there.map(\.sky).max { order.firstIndex(of: $0)! < order.firstIndex(of: $1)! } ?? .clear)
    }

    /// The time to set off at: dry before all else, then neither cold nor hot, and back before the sun sets. Nil when the
    /// day has no room for the walk any more.
    public var best: Date? {
        let last = light.upperBound - length
        // Longer than the day: as early as it gets.
        guard last >= light.lowerBound else { return earliest <= light.lowerBound ? start(near: light.lowerBound) : nil }
        // At a full quarter of an hour, never before the sun is up.
        let first = (max(earliest, light.lowerBound).timeIntervalSinceReferenceDate / Self.step).rounded(.up) * Self.step
        var best: (start: Date, cost: Double)?
        for at in stride(from: first, through: last.timeIntervalSinceReferenceDate, by: Self.step) {
            let start = Date(timeIntervalSinceReferenceDate: at), cost = cost(from: start)
            if best == nil || cost < best!.cost - 1e-9 { best = (start, cost) }
        }
        return best?.start
    }

    private func cost(from start: Date) -> Double {
        let end = start + max(length, 1)
        var sum = 0.0, seconds = 0.0
        for hour in hours {
            let part = min(hour.end, end).timeIntervalSince(max(hour.start, start))
            guard part > 0 else { continue }
            let mild = max(abs(hour.celsius - 14) - 4, 0) / 20, windy = max(hour.wind - 8, 0) / 8
            let rough = hour.sky == .storm ? 2.0 : hour.sky == .ice ? 1 : 0
            sum += (3 * hour.wet + mild + windy + rough) * part
            seconds += part
        }
        // All else alike, two hours after sunrise: nobody likes to hurry, and there is light left at the end.
        let habit = abs(start.timeIntervalSince(light.lowerBound) - 7200) / 3600 * 0.02
        return (seconds > 0 ? sum / seconds : 0) + habit
    }
}
