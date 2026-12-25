import WatchData
import WatchStore

/// What can be followed over weeks and years. The four `activity…` and `load` count per week.
public enum TrendMeasure: String, CaseIterable, Sendable {
    case restingHeart, hrv, sleep, sleepScore, steps, floors, activeMinutes, calories, stress, energy, breathing, oxygen,
        load, vo2Max, activityTime, activityDistance, activityClimb

    /// Summed from the recorded activities; a day without one counts as nothing.
    public var isActivity: Bool { [.activityTime, .activityDistance, .activityClimb].contains(self) }

    /// Says something only once the day is over.
    var needsWholeDay: Bool { [.steps, .floors, .activeMinutes, .calories, .stress, .energy].contains(self) }

    /// The smallest difference worth mentioning, in the measure's own unit.
    var floor: Double {
        switch self {
        case .restingHeart, .vo2Max: 0.5
        case .hrv, .sleepScore, .stress, .energy, .floors: 1
        case .sleep, .activityTime: 5
        case .steps: 200
        case .activeMinutes: 2
        case .calories: 20
        case .breathing: 0.15
        case .oxygen: 0.3
        case .load: 10
        case .activityDistance: 500
        case .activityClimb: 30
        }
    }
}

/// How long one point of a line stands for. Weeks begin on Monday.
public enum TrendStep: Sendable { case day, week, month }

/// One day of one measure.
struct TrendValue: Equatable {
    var day: Int
    var value: Double
    var lowest: Double?
    var highest: Double?
}

/// Reads the days `from...through` of measures, each kind of data only once and only the columns it needs.
struct TrendReading {
    let store: WatchStore
    let from: Int, through: Int
    /// The day that is still going on, whose totals say little.
    let unfinished: Int?
    private let pages: Pages
    private var offsetsRead: ClockOffsets?
    private var nightsRead: [NightFacts]?
    private var activitiesRead: [(day: Int, activity: ActivitySummary)]?

    init(_ pages: Pages, from: Int, through: Int) throws {
        (self.pages, store) = (pages, pages.store)
        (self.from, self.through) = (from, through)
        // The day after the span too: it tells whether the last one is over.
        let ends = try store.clocks(from: LocalDay(daysSince1970: through - 30), through: LocalDay(daysSince1970: through + 1))
        unfinished = ends.last.flatMap {
            $0.day.daysSince1970 <= through && $0.asOf < $0.day.daysSince1970 * 86400 - $0.utcOffset + 23 * 3600
                ? $0.day.daysSince1970 : nil
        }
    }

    /// The watch's clock at each time, from the day records.
    private mutating func offsets() throws -> ClockOffsets {
        if let offsetsRead { return offsetsRead }
        let clocks = try store.clocks(from: LocalDay(daysSince1970: from), through: LocalDay(daysSince1970: through + 1))
        let read = ClockOffsets(clocks.map {
            Point(time: $0.day.daysSince1970 * 86400 - $0.utcOffset, value: Double($0.utcOffset / 60))
        }, otherwise: try pages.offsetNow())
        offsetsRead = read
        return read
    }

    /// Oldest first, one a day at most.
    mutating func values(_ measure: TrendMeasure) throws -> [TrendValue] {
        var result: [TrendValue] = []
        let first = LocalDay(daysSince1970: from), last = LocalDay(daysSince1970: through)
        func records(_ value: DayValue) throws -> [TrendValue] {
            try store.values(value, from: first, through: last).map { TrendValue(day: $0.day.daysSince1970, value: $0.value) }
        }
        switch measure {
        case .restingHeart: result = try records(.restingHeartRate)
        case .hrv: result = try records(.hrvLastNight)
        case .steps: result = try records(.steps)
        case .floors: result = try records(.floors)
        case .activeMinutes: result = try records(.intensityMinutes)
        case .calories: result = try records(.activeCalories)
        case .sleep, .sleepScore, .breathing, .oxygen:
            result = try nights().compactMap { night in
                let day = night.day.daysSince1970
                switch measure {
                case .sleep: return TrendValue(day: day, value: Double(night.asleepMinutes))
                case .sleepScore: return night.score.map { TrendValue(day: day, value: Double($0)) }
                case .breathing: return night.respiration.map { TrendValue(day: day, value: $0) }
                default: return night.spo2.map { TrendValue(day: day, value: $0) }
                }
            }
        case .stress, .energy:
            result = try store.daily(measure == .stress ? .stress : .bodyBattery, from: first, through: last).map {
                TrendValue(day: $0.day.daysSince1970, value: $0.average, lowest: $0.lowest, highest: $0.highest)
            }
        case .load:
            let offset = try offsets().offset(at: through * 86400)
            let weeks = try store.trainingLoad(weeks: (through - from) / 7 + 1, before: (through + 1) * 86400 - offset)
            result = weeks.map { TrendValue(day: $0.week.daysSince1970, value: Double($0.load)) }
        case .vo2Max:
            let offsets = try offsets()
            let offset = offsets.offset(at: through * 86400)
            result = try store.vo2Max(from: from * 86400 - offset, to: (through + 1) * 86400 - offset).map {
                TrendValue(day: Clock.day(of: offsets.minute($0.time)), value: $0.value)
            }
        case .activityTime, .activityDistance, .activityClimb:
            result = try activityDays(measure)
        }
        if measure.needsWholeDay, let unfinished { result.removeAll { $0.day == unfinished } }
        return result
    }

    /// Every day since the first activity, those without one as zero. None for a measure no activity has.
    private mutating func activityDays(_ measure: TrendMeasure) throws -> [TrendValue] {
        let activities = try activities()
        guard let oldest = activities.first?.day else { return [] }
        var sums = [Double](repeating: 0, count: max(0, through - max(from, oldest) + 1))
        var isAny = false
        for (day, activity) in activities where day >= from {
            let amount: Double? = switch measure {
            case .activityTime: Double(activity.duration) / 60
            case .activityDistance: activity.distance
            default: activity.ascent.map(Double.init)
            }
            if let amount, amount > 0 {
                sums[day - max(from, oldest)] += amount
                isAny = true
            }
        }
        return isAny ? sums.enumerated().map { TrendValue(day: max(from, oldest) + $0.offset, value: $0.element) } : []
    }

    /// Those up to `through`, oldest first, with the local day each began on.
    private mutating func activities() throws -> [(day: Int, activity: ActivitySummary)] {
        if let activitiesRead { return activitiesRead }
        let offsets = try offsets()
        let read = try store.activities(before: (through + 2) * 86400, limit: .max).reversed().compactMap {
            let day = Clock.day(of: offsets.minute($0.start))
            return day <= through ? (day: day, activity: $0) : nil
        }
        activitiesRead = read
        return read
    }

    private mutating func nights() throws -> [NightFacts] {
        if let nightsRead { return nightsRead }
        let read = try store.nightFacts(from: LocalDay(daysSince1970: from), through: LocalDay(daysSince1970: through))
        nightsRead = read
        return read
    }

    func stages(from first: Int) throws -> [SleepStage: Double]? {
        var sums: [SleepStage: Double] = [:], all = 0.0
        let seconds = try store.stageSeconds(from: LocalDay(daysSince1970: first), through: LocalDay(daysSince1970: through))
        for (level, time) in seconds {
            guard let level = SleepLevel(rawValue: level), let kind = SleepStage(level) else { continue }
            sums[kind, default: 0] += Double(time)
            all += Double(time)
        }
        return all > 0 ? sums.mapValues { $0 / all } : nil
    }
}

/// Weeks and months of days since 1970.
public enum Days {
    /// Day 0 was a Thursday.
    public static func monday(_ day: Int) -> Int { day - ((day + 3) % 7 + 7) % 7 }

    /// The first day of its month, by the Gregorian calendar (H. Hinnant's days-from-civil, read backwards).
    public static func month(_ day: Int) -> Int {
        let z = day + 719_468, era = (z >= 0 ? z : z - 146_096) / 146_097, doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100), month = (5 * doy + 2) / 153
        return day - (doy - (153 * month + 2) / 5)
    }

    /// The first day of the month after the one that begins on `start`.
    static func nextMonth(_ start: Int) -> Int { month(start + 32) }
}
