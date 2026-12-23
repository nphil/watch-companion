import Foundation

/// What the watch learns about the phone.
public struct Phone: Equatable, Sendable {
    public var name: String
    public var maker: String
    public var model: String
    public var locale: String

    public init(name: String, maker: String, model: String, locale: String) {
        self.name = name
        self.maker = maker
        self.model = model
        self.locale = locale
    }
}

/// The clock the watch sets itself by. The watch counts seconds from 1989-12-31 00:00 UTC.
public struct PhoneTime: Equatable, Sendable {
    package static let epoch = 631_065_600

    package var now: UInt32
    package var offset: Int32
    package var summerEnds: UInt32
    package var summerStarts: UInt32

    public init(at date: Date = .now, in zone: TimeZone = .current) {
        now = Self.count(date)
        offset = Int32(zone.secondsFromGMT(for: date))
        (summerEnds, summerStarts) = (0, 0)
        var from = date
        for _ in 0..<2 {
            guard let change = zone.nextDaylightSavingTimeTransition(after: from) else { break }
            if zone.isDaylightSavingTime(for: change + 1) {
                summerStarts = Self.count(change)
            } else {
                summerEnds = Self.count(change)
            }
            from = change
        }
    }

    package static func count(_ date: Date) -> UInt32 {
        UInt32(clamping: Int(date.timeIntervalSince1970.rounded(.down)) - epoch)
    }

    public static func date(_ count: UInt32) -> Date {
        Date(timeIntervalSince1970: Double(Int(count) + epoch))
    }
}
