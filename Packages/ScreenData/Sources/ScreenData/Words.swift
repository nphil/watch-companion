import Foundation

/// Writes times, days, lengths and distances the way the iPhone is set.
public struct Words: Sendable {
    public var locale: Locale
    public var isImperial: Bool
    public var hasHalves: Bool

    public init(locale: Locale = .autoupdatingCurrent) {
        self.locale = locale
        isImperial = locale.measurementSystem == .us || locale.measurementSystem == .uk
        hasHalves = [.oneToTwelve, .zeroToEleven].contains(locale.hourCycle)
    }

    // MARK: Times

    /// "4:12" and "PM", or "16:12" and nothing.
    public func clock(_ minute: Double) -> (time: String, half: String?) {
        let m = Int(Clock.ofDay(minute)) % 1440
        let minutes = m % 60 < 10 ? "0\(m % 60)" : "\(m % 60)"
        guard hasHalves else { return ("\(m / 60):\(minutes)", nil) }
        return ("\((m / 60 + 11) % 12 + 1):\(minutes)", m < 720 ? "AM" : "PM")
    }

    public func time(_ minute: Double) -> String {
        let clock = clock(minute)
        return clock.half.map { "\(clock.time)\u{202F}\($0)" } ?? clock.time
    }

    /// "9 AM" or "9:00".
    public func hour(_ hour: Int) -> String {
        hasHalves ? "\((hour + 11) % 12 + 1) \(hour % 24 < 12 ? "AM" : "PM")" : "\(hour % 24):00"
    }

    /// "Today", "Yesterday", "Saturday", "Dec 6".
    public func day(_ day: Int, today: Int) -> String {
        switch today - day {
        case 0: "Today"
        case 1: "Yesterday"
        case 2...6: weekday(day)
        default: date(day)
        }
    }

    /// "Today, Dec 22".
    public func dated(_ day: Int, today: Int) -> String {
        "\((0...1).contains(today - day) ? self.day(day, today: today) : weekday(day)), \(date(day))"
    }

    public func weekday(_ day: Int) -> String { style(day, .dateTime.weekday(.wide)) }
    public func shortWeekday(_ day: Int) -> String { style(day, .dateTime.weekday(.abbreviated)) }
    public func date(_ day: Int) -> String { style(day, .dateTime.month(.abbreviated).day()) }

    public func month(_ day: Int) -> String { style(day, .dateTime.month(.abbreviated)) }

    private func style(_ day: Int, _ format: Date.FormatStyle) -> String {
        var format = format.locale(locale)
        format.timeZone = .gmt
        return Date(timeIntervalSince1970: Double(day) * 86400 + 43200).formatted(format)
    }

    /// "40 min", "7 h 47 m".
    public func length(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        return m < 60 ? "\(m)\u{A0}min" : "\(m / 60)\u{A0}h\u{A0}\(m % 60)\u{A0}m"
    }

    /// "40 min", "34 h": how long something still takes.
    public func left(_ minutes: Double) -> String {
        minutes < 60 ? length(max(minutes, 1)) : "\(Int((minutes / 60).rounded()))\u{A0}h"
    }

    /// "20 min ago", "2 hours ago".
    public func ago(_ minutes: Double) -> String {
        let m = Int(minutes)
        switch m {
        case ..<60: return "\(m) min ago"
        case ..<1440: return m < 120 ? "1 hour ago" : "\(m / 60) hours ago"
        default: return m < 2880 ? "1 day ago" : "\(m / 1440) days ago"
        }
    }

    // MARK: Amounts

    public func number(_ value: Double, places: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(places)).locale(locale))
    }

    public func distance(_ metres: Double) -> String {
        "\(number(metres / (isImperial ? 1609.344 : 1000), places: 1)) \(isImperial ? "mi" : "km")"
    }

    public func height(_ metres: Double) -> String {
        "\(number(isImperial ? metres / 0.3048 : metres)) \(isImperial ? "ft" : "m")"
    }

    /// Metres a second.
    public func speed(_ speed: Double) -> String {
        "\(number(speed * (isImperial ? 2.236936 : 3.6), places: 1)) \(isImperial ? "mph" : "km/h")"
    }

    /// "10:00 /mi".
    public func pace(_ speed: Double) -> String {
        let seconds = Int(((isImperial ? 1609.344 : 1000) / max(speed, 0.1)).rounded())
        return "\(seconds / 60):\(seconds % 60 < 10 ? "0" : "")\(seconds % 60) /\(isImperial ? "mi" : "km")"
    }
}
