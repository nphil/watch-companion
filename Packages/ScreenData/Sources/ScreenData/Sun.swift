import Foundation

/// A place on earth, in degrees.
public struct Place: Equatable, Sendable, Codable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        (self.latitude, self.longitude) = (latitude, longitude)
    }
}

public enum Sun {
    /// Sunrise and sunset of a day on a clock `offset` seconds from UTC, in minutes since 1970 on that clock. Nil
    /// where the sun does not rise or does not set that day. Good to about a minute (the almanac's short formulas).
    public static func daylight(day: Int, at place: Place, offset: Int) -> (rise: Double, set: Double)? {
        let solarNoonUTC = Double(day) + 0.5 - place.longitude / 360
        func rad(_ degrees: Double) -> Double { degrees * .pi / 180 }
        // Days since 2000-01-01 12:00 UTC.
        let d = solarNoonUTC - 10957.5
        let anomaly = rad((357.5291 + 0.98560028 * d).truncatingRemainder(dividingBy: 360))
        let centre = 1.9148 * sin(anomaly) + 0.02 * sin(2 * anomaly) + 0.0003 * sin(3 * anomaly)
        let longitude = rad((357.5291 + 0.98560028 * d + centre + 102.9372 + 180).truncatingRemainder(dividingBy: 360))
        let transit = solarNoonUTC + 0.0053 * sin(anomaly) - 0.0069 * sin(2 * longitude)
        let declination = asin(sin(longitude) * sin(rad(23.4393)))
        let latitude = rad(place.latitude)
        let angle = (sin(rad(-0.833)) - sin(latitude) * sin(declination)) / (cos(latitude) * cos(declination))
        guard abs(angle) < 1 else { return nil }
        let half = acos(angle) / (2 * .pi)
        func minute(_ days: Double) -> Double { days * 1440 + Double(offset) / 60 }
        return (minute(transit - half), minute(transit + half))
    }
}
