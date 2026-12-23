import Foundation
import WatchLink

extension WatchIdentity {
    /// What a Garmin watch says about itself. `firmware` counts hundredths: 1225 is 12.25.
    package static func garmin(product: UInt16, unit: UInt32, firmware: UInt16, name: String,
                               model: String) -> WatchIdentity {
        WatchIdentity(maker: "Garmin", model: model, name: name, serial: String(unit),
                      firmware: String(format: "%d.%02d", firmware / 100, firmware % 100),
                      productNumber: Int(product))
    }
}

/// The abilities the watch lists, one bit each. Numbers and names: docs/research/08 in the notes repository.
public struct WatchFeatures: Equatable, Sendable {
    package let bits: [UInt8]

    package init(bits: [UInt8]) {
        self.bits = bits
    }

    public func has(_ bit: Int) -> Bool {
        bits.indices.contains(bit / 8) && bits[bit / 8] >> (bit % 8) & 1 == 1
    }

    public var count: Int { bits.reduce(0) { $0 + $1.nonzeroBitCount } }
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
