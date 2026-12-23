import Foundation
import WatchData

/// The watch counts seconds from the start of 31 December 1989 (UTC).
public enum WatchTime {
    public static let unixEpochOffset: TimeInterval = 631_065_600

    /// Nil for small values: those count from when the watch was switched on, not from a date.
    public static func date(_ seconds: Int) -> Date? {
        seconds >= 0x1000_0000 && seconds < 0xFFFF_FFFF
            ? Date(timeIntervalSince1970: unixEpochOffset + TimeInterval(seconds)) : nil
    }
}

public enum FileKind: Equatable, Hashable, Sendable {
    case activity, monitoring, sleep, heartRateVariability, metrics, changelog
    /// Holds solar readings (likely the meaning of this type).
    case solar
    case other(Int)

    public init(type: Int) {
        switch type {
        case 4: self = .activity
        case 15, 28, 32: self = .monitoring
        case 41: self = .changelog
        case 44: self = .metrics
        case 49: self = .sleep
        case 58: self = .solar
        case 68: self = .heartRateVariability
        default: self = .other(type)
        }
    }
}

/// Enough to recognise a file that was already imported.
public struct FileIdentity: Hashable, Sendable {
    public var type: Int?
    public var manufacturer: Int?
    public var product: Int?
    public var serial: Int?
    public var number: Int?
    public var created: Date?
    public var byteCount: Int
    public var checksums: [UInt16]
}

/// Everything one file of the watch holds. What it says about the wearer is `report`, whose parts can be read
/// straight off the file.
@dynamicMemberLookup
public struct GarminFile: Equatable, Sendable {
    public var kind: FileKind
    public var identity: FileIdentity
    public var integrity: FitIntegrity
    /// The local days the file's messages span, oldest first.
    public var days: [LocalDay]
    public var report: WatchReport

    public subscript<Part>(dynamicMember part: KeyPath<WatchReport, Part>) -> Part { report[keyPath: part] }

    /// `defaultUTCOffset` is used for files that do not carry their own time zone, normally the phone's.
    public init(_ bytes: [UInt8], defaultUTCOffset: Int = 0) throws(FitFile.NotFit) {
        self.init(try FitFile(bytes), defaultUTCOffset: defaultUTCOffset)
    }

    public init(_ file: FitFile, defaultUTCOffset: Int = 0) {
        var identity = FileIdentity(byteCount: file.bytes.count, checksums: file.checksums)
        var monitoring = MonitoringReader(), sleep = SleepReader(), metrics = MetricsReader()
        var activity = ActivityReader()
        var solar: [SolarReading] = [], battery: [BatteryReading] = []
        var offset: Int?
        var earliest = UInt32.max, latest: UInt32 = 0
        var hasIdentity = false

        for i in 0..<file.count {
            let message = file[i]
            if let time = message.timestamp, time >= 0x1000_0000 {
                earliest = min(earliest, time)
                latest = max(latest, time)
            }
            switch message.number {
            case MessageNumber.fileIdentity:
                guard !hasIdentity else { break }
                hasIdentity = true
                identity.type = message.integer(0)
                identity.manufacturer = message.integer(1)
                identity.product = message.integer(2)
                identity.serial = message.integer(3)
                identity.created = message.date(4)
                identity.number = message.integer(5)
                if let created = message.integer(4), created >= 0x1000_0000 {
                    earliest = min(earliest, UInt32(truncatingIfNeeded: created))
                    latest = max(latest, UInt32(truncatingIfNeeded: created))
                }
            case MessageNumber.record:
                if activity.isUnreserved { activity.reserveCapacity(points: file.count - i) }
                activity.read(message)
            case MessageNumber.monitoring, MessageNumber.breathing, MessageNumber.bloodOxygen,
                 MessageNumber.restingHeartRate, MessageNumber.altitude:
                monitoring.read(message)
            case MessageNumber.stress:
                if let time = message.integer(1), time >= 0x1000_0000 {
                    earliest = min(earliest, UInt32(truncatingIfNeeded: time))
                    latest = max(latest, UInt32(truncatingIfNeeded: time))
                }
                monitoring.read(message)
            case MessageNumber.monitoringInformation:
                offset = offset ?? Self.offset(message, local: 0)
                monitoring.read(message)
            case MessageNumber.metricsTime:
                offset = offset ?? Self.offset(message, local: 0)
            case MessageNumber.timestampCorrelation:
                offset = offset ?? Self.offset(message, local: 3)
            case MessageNumber.activity:
                offset = offset ?? Self.offset(message, local: 5)
            case MessageNumber.sleepInformation:
                offset = offset ?? Self.offset(message, local: 2)
            case MessageNumber.event:
                sleep.read(message)
                activity.read(message)
            case MessageNumber.sleepLevel, MessageNumber.sleepAssessment, MessageNumber.restlessMoments,
                 MessageNumber.nap, MessageNumber.skinTemperature:
                sleep.read(message)
            case MessageNumber.session, MessageNumber.lap, MessageNumber.sport, MessageNumber.timeInZone:
                activity.read(message)
            case MessageNumber.solar:
                if let time = message.date, let level = message.integer(0) {
                    solar.append(SolarReading(time: time, level: level, status: message.integer(1)))
                }
            case MessageNumber.deviceInformation:
                // Index 0 is the watch itself; other indexes are its parts and paired sensors.
                if message.integer(0) == 0, let time = message.date, let level = message.number(32) {
                    battery.append(BatteryReading(time: time, level: level))
                }
            case MessageNumber.battery:
                if let time = message.date, let level = message.number(2) {
                    battery.append(BatteryReading(time: time, level: level))
                }
            default:
                metrics.read(message)
            }
        }

        let utcOffset = offset ?? defaultUTCOffset
        var days: [LocalDay] = []
        if earliest <= latest, let from = WatchTime.date(Int(earliest)), let to = WatchTime.date(Int(latest)) {
            // Something stamped exactly midnight at the end still belongs to the day before.
            let first = LocalDay(from, utcOffset: utcOffset)
            let last = max(first, LocalDay(to - 1, utcOffset: utcOffset))
            // A damaged date must not produce millions of days.
            let count = min(last.daysSince1970 - first.daysSince1970, 366)
            days = (0...count).map { LocalDay(daysSince1970: first.daysSince1970 + $0) }
        }

        kind = FileKind(type: identity.type ?? -1)
        self.identity = identity
        integrity = file.integrity
        self.days = days
        report = WatchReport(key: Self.key(of: identity), isIntact: file.integrity.isIntact, utcOffset: utcOffset,
                             monitoring: monitoring.finished(utcOffset: utcOffset), sleep: sleep.finished(),
                             heartRateVariability: metrics.variability, metrics: metrics.metrics,
                             activity: activity.finished(), solar: solar, battery: battery)
    }

    /// The same file of the watch keeps its key while it grows.
    private static func key(of identity: FileIdentity) -> String? {
        guard let created = identity.created else { return nil }
        let numbers = [identity.type, identity.manufacturer, identity.product, identity.serial, identity.number]
        return (numbers.map { $0 ?? 0 } + [Int(created.timeIntervalSince1970)])
            .map(String.init).joined(separator: "-")
    }

    /// The difference between a message's local time field and its timestamp, rounded to a quarter hour.
    private static func offset(_ message: FitMessage, local field: UInt8) -> Int? {
        guard let local = message.integer(field), let time = message.timestamp else { return nil }
        let difference = local - Int(time)
        guard abs(difference) <= 14 * 3600 else { return nil }
        return Int((Double(difference) / 900).rounded()) * 900
    }
}

/// Reads the files of a Garmin watch (FIT).
public struct GarminReader: WatchReader {
    public let version = 1

    public init() {}

    public func read(_ bytes: [UInt8], defaultUTCOffset: Int) -> WatchReport? {
        (try? GarminFile(bytes, defaultUTCOffset: defaultUTCOffset))?.report
    }

    /// Whether `longer` holds every record of `shorter`: all but the header (it gives the length) and the two
    /// checksum bytes at the end.
    public func covers(_ longer: [UInt8], _ shorter: [UInt8]) -> Bool {
        guard let header = shorter.first.map(Int.init), longer.first.map(Int.init) == header,
              shorter.count > header + 2, longer.count >= shorter.count else { return false }
        return longer[header..<shorter.count - 2] == shorter[header..<shorter.count - 2]
    }
}
