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

    /// "Dec 6", and with the year for one of another year.
    public func longDate(_ day: Int, today: Int) -> String {
        let year = Date.FormatStyle.dateTime.year()
        return style(day, year) == style(today, year) ? date(day) : style(day, .dateTime.month(.abbreviated).day().year())
    }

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

    /// How far a step goes, with as many places as it takes up to two: "0.25 mi", "1 km".
    public func stepDistance(_ metres: Double) -> String {
        let value = metres / (isImperial ? 1609.344 : 1000)
        let number = value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
        return "\(number) \(isImperial ? "mi" : "km")"
    }

    /// How long a step lasts: "10 min", "1:30".
    public func stepTime(_ seconds: Int) -> String {
        seconds % 60 == 0 ? length(Double(seconds / 60)) : minutes(seconds)
    }

    private func minutes(_ seconds: Int) -> String {
        "\(seconds / 60):\(seconds % 60 < 10 ? "0" : "")\(seconds % 60)"
    }

    public func height(_ metres: Double) -> String {
        "\(number(isImperial ? metres / 0.3048 : metres)) \(isImperial ? "ft" : "m")"
    }

    /// Metres a second.
    public func speed(_ speed: Double) -> String {
        "\(number(speed * (isImperial ? 2.236936 : 3.6), places: 1)) \(isImperial ? "mph" : "km/h")"
    }

    /// The same for the wind, which nobody needs so exactly: "12 mph".
    public func wind(_ speed: Double) -> String {
        "\(number(speed * (isImperial ? 2.236936 : 3.6))) \(isImperial ? "mph" : "km/h")"
    }

    /// "46°", in the degrees the iPhone is set to. The United Kingdom has miles and Celsius.
    public func temperature(_ celsius: Double) -> String { "\(number(degrees(celsius)))°" }

    /// "38° to 46°", or "46°" for as good as one.
    public func temperatures(_ celsius: ClosedRange<Double>) -> String {
        let low = temperature(celsius.lowerBound), high = temperature(celsius.upperBound)
        return low == high ? high : "\(low) to \(high)"
    }

    private func degrees(_ celsius: Double) -> Double {
        // Never "-0".
        let value = (locale.measurementSystem == .us ? celsius * 1.8 + 32 : celsius).rounded()
        return value == 0 ? 0 : value
    }

    // MARK: Trends

    /// A value of a measure with its unit: "48 bpm", "7 h 47 m", "8,421 steps". `spoken` writes the units out.
    public func value(_ value: Double, of measure: TrendMeasure, spoken: Bool = false) -> String {
        switch measure {
        case .sleep, .activityTime: return spoken ? spokenLength(value) : length(value)
        case .activityDistance:
            return spoken ? "\(number(value / (isImperial ? 1609.344 : 1000), places: 1)) \(isImperial ? "miles" : "kilometers")"
                : distance(value)
        case .activityClimb:
            return spoken ? "\(number(isImperial ? value / 0.3048 : value)) \(isImperial ? "feet" : "meters")" : height(value)
        default: break
        }
        let amount = number(value, places: measure == .breathing || measure == .vo2Max ? 1 : 0)
        let unit: String = switch measure {
        case .restingHeart: spoken ? "beats per minute" : "bpm"
        case .hrv: spoken ? "milliseconds" : "ms"
        case .steps: "steps"
        case .floors: "floors"
        case .activeMinutes: spoken ? "minutes" : "min"
        case .calories: spoken ? "calories" : "cal"
        case .breathing: spoken ? "breaths per minute" : "breaths/min"
        case .oxygen: spoken ? "percent" : "%"
        default: ""
        }
        if unit.isEmpty { return amount }
        return unit == "%" ? "\(amount)%" : "\(amount)\u{A0}\(unit)"
    }

    /// A difference: "+3 bpm", "-12 min", spoken "up 3 beats per minute". Nothing left after rounding has no sign.
    public func change(_ change: Double, of measure: TrendMeasure, spoken: Bool = false) -> String {
        let size = value(abs(change), of: measure, spoken: spoken)
        if size == value(0, of: measure, spoken: spoken) { return spoken ? "no change" : size }
        if spoken { return "\(change > 0 ? "up" : "down") \(size)" }
        return "\(change > 0 ? "+" : "-")\(size)"
    }

    private func spokenLength(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        let rest = "\(m % 60) \(m % 60 == 1 ? "minute" : "minutes")"
        return m < 60 ? rest : "\(m / 60) \(m < 120 ? "hour" : "hours") \(rest)"
    }

    /// "10:00 /mi".
    public func pace(_ speed: Double) -> String {
        "\(minutes(paceSeconds(speed))) /\(isImperial ? "mi" : "km")"
    }

    /// "9:00 to 8:00 /mi".
    public func paces(slow: Double, fast: Double) -> String {
        "\(minutes(paceSeconds(slow))) to \(pace(fast))"
    }

    private func paceSeconds(_ speed: Double) -> Int {
        Int(((isImperial ? 1609.344 : 1000) / max(speed, 0.1)).rounded())
    }
}
