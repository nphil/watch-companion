/// Everything one piece of a watch's data says. A part is nil or empty when the piece says nothing about it.
public struct WatchReport: Equatable, Sendable {
    /// The same while the piece grows, so that a longer copy is known again; nil if nothing tells it apart.
    public var key: String?
    /// False when parts of the piece could not be read.
    public var isIntact: Bool
    /// Local time minus UTC in seconds, from the watch where it says so.
    public var utcOffset: Int

    public var monitoring: Monitoring?
    public var sleep: Sleep?
    public var heartRateVariability: HeartRateVariability?
    public var metrics: TrainingMetrics?
    public var activity: Activity?
    public var solar: [SolarReading]
    public var battery: [BatteryReading]

    public init(key: String? = nil, isIntact: Bool = true, utcOffset: Int = 0, monitoring: Monitoring? = nil,
                sleep: Sleep? = nil, heartRateVariability: HeartRateVariability? = nil,
                metrics: TrainingMetrics? = nil, activity: Activity? = nil, solar: [SolarReading] = [],
                battery: [BatteryReading] = []) {
        self.key = key
        self.isIntact = isIntact
        self.utcOffset = utcOffset
        self.monitoring = monitoring
        self.sleep = sleep
        self.heartRateVariability = heartRateVariability
        self.metrics = metrics
        self.activity = activity
        self.solar = solar
        self.battery = battery
    }
}

/// How one brand's data is read. The pieces are kept as the watch gave them, so they can be read again when the
/// reading gets better.
public protocol WatchReader: Sendable {
    /// Raise when the same bytes read differently: everything is then computed again from the kept pieces.
    var version: Int { get }
    /// Nil when the bytes are nothing this reader knows. `defaultUTCOffset` (seconds) is for data that carries no
    /// time zone of its own, normally the phone's.
    func read(_ bytes: [UInt8], defaultUTCOffset: Int) -> WatchReport?
    /// Whether `longer` holds everything `shorter` does: the same piece, grown.
    func covers(_ longer: [UInt8], _ shorter: [UInt8]) -> Bool
}
