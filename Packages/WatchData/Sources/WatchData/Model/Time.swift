import Foundation

/// The watch counts seconds from the start of 31 December 1989 (UTC).
public enum WatchTime {
    public static let unixEpochOffset: TimeInterval = 631_065_600

    /// Nil for small values: those count from when the watch was switched on, not from a date.
    public static func date(_ seconds: Int) -> Date? {
        seconds >= 0x1000_0000 && seconds < 0xFFFF_FFFF
            ? Date(timeIntervalSince1970: unixEpochOffset + TimeInterval(seconds)) : nil
    }
}

/// A calendar day where the watch was, counted in days since 1 January 1970.
public struct LocalDay: Hashable, Comparable, Sendable {
    public var daysSince1970: Int

    public init(daysSince1970: Int) {
        self.daysSince1970 = daysSince1970
    }

    /// `utcOffset` is the difference between local time and UTC in seconds, positive east of Greenwich.
    public init(_ date: Date, utcOffset: Int) {
        daysSince1970 = Int(((date.timeIntervalSince1970 + TimeInterval(utcOffset)) / 86400).rounded(.down))
    }

    public func start(utcOffset: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(daysSince1970 * 86400 - utcOffset))
    }

    public var components: DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.dateComponents([.year, .month, .day], from: start(utcOffset: 0))
    }

    public static func < (a: LocalDay, b: LocalDay) -> Bool { a.daysSince1970 < b.daysSince1970 }
}

/// One value at one moment.
public struct Sample<Value: Equatable & Sendable>: Equatable, Sendable {
    public var time: Date
    public var value: Value

    public init(time: Date, value: Value) {
        self.time = time
        self.value = value
    }
}
