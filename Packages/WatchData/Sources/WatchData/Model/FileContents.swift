import Foundation

/// Everything one file of the watch holds. A part is nil when the file says nothing about it.
public struct FileContents: Equatable, Sendable {
    public var kind: FileKind
    public var identity: FileIdentity
    public var integrity: FitIntegrity
    /// Local time minus UTC in seconds, from the file where it says so.
    public var utcOffset: Int
    /// The local days the file's messages span, oldest first.
    public var days: [LocalDay]

    public var monitoring: Monitoring?
    public var sleep: Sleep?
    public var heartRateVariability: HeartRateVariability?
    public var metrics: TrainingMetrics?
    public var activity: Activity?
    public var solar: [SolarReading]
    public var battery: [BatteryReading]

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
        self.utcOffset = utcOffset
        self.days = days
        self.monitoring = monitoring.finished(utcOffset: utcOffset)
        self.sleep = sleep.finished()
        heartRateVariability = metrics.variability
        self.metrics = metrics.metrics
        self.activity = activity.finished()
        self.solar = solar
        self.battery = battery
    }

    /// The difference between a message's local time field and its timestamp, rounded to a quarter hour.
    private static func offset(_ message: FitMessage, local field: UInt8) -> Int? {
        guard let local = message.integer(field), let time = message.timestamp else { return nil }
        let difference = local - Int(time)
        guard abs(difference) <= 14 * 3600 else { return nil }
        return Int((Double(difference) / 900).rounded()) * 900
    }
}
