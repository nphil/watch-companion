import Foundation
import WatchData
import WatchStore

/// What can be followed over weeks and years. The four `activity…` and `load` count per week.
public enum TrendMeasure: String, CaseIterable, Sendable {
    case restingHeart, hrv, sleep, sleepScore, steps, floors, activeMinutes, calories, stress, energy, breathing, oxygen,
        load, vo2Max, activityTime, activityDistance, activityClimb

    /// Nil where neither way is the better one.
    public var higherIsBetter: Bool? {
        switch self {
        case .restingHeart, .stress: false
        case .breathing, .load: nil
        default: true
        }
    }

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

public enum TrendSpan: CaseIterable, Sendable { case month, halfYear, year, all }

/// How long one point of a line stands for. Weeks begin on Monday.
public enum TrendStep: Sendable { case day, week, month }

public enum TrendVerdict: Sendable { case good, bad, neither }

/// The newest state of one measure against what is usual for this person.
public struct Trend: Equatable, Sendable, Identifiable {
    public var measure: TrendMeasure
    /// The average of the newest days that have a value: 7 of them; for `load` the last four weeks, for `vo2Max` the
    /// values of the 28 days up to the newest, for activities the last four weeks as a weekly total.
    public var value: Double
    /// Of the newest value, in days since 1970.
    public var day: Int
    /// The median of the twelve months before those days; nil with less than 14 days of values.
    public var usual: Double?
    /// The difference is more than chance: see `Change`.
    public var isReal = false
    /// `neither` unless the difference is real.
    public var verdict = TrendVerdict.neither
    /// Up to 26 weeks (fewer days each when less is known), oldest first; nil where there is nothing.
    public var series: [Double?]

    public var id: TrendMeasure { measure }
    /// `value` minus `usual`.
    public var change: Double? { usual.map { value - $0 } }
}

public struct TrendPoint: Equatable, Sendable, Identifiable {
    /// The first day of its step.
    public var day: Int
    /// The average of the step's days, for activities their total; nil where there is nothing.
    public var value: Double?
    /// For stress and energy the lowest and highest reading. For sleep the average time of falling asleep and of
    /// waking, in minutes from the midnight that begins the day (negative: before it).
    public var lowest: Double?
    public var highest: Double?

    public var id: Int { day }
}

/// One day of a line, to name a best and a worst.
public struct TrendDay: Equatable, Sendable {
    public var day: Int
    public var value: Double
}

/// The line of one measure over a span.
public struct TrendLine: Equatable, Sendable {
    public var measure: TrendMeasure
    public var span: TrendSpan
    public var step: TrendStep
    /// The days shown.
    public var days: ClosedRange<Int>
    /// One for each step, oldest first, gaps included.
    public var points: [TrendPoint]
    /// Where the person's own points of this step usually lie (the middle 80 percent of the last twelve months).
    public var usual: ClosedRange<Double>?
    /// Of the days of the span, and of the same length of time before it. For activities and `load` per week.
    public var average: Double?
    public var before: Double?
    /// The days that were best and worst (the highest and lowest where neither way is better); no worst for activities.
    public var best: TrendDay?
    public var worst: TrendDay?
    /// For sleep: the share of each stage in the time of all nights, adding up to 1.
    public var stages: [SleepStage: Double]?
    /// For load: the band the watch calls optimal now.
    public var optimal: ClosedRange<Int>?
    /// For steps: the watch's goal.
    public var goal: Int?

    /// The point with a value that lies closest, for a finger on the line.
    public func nearest(to day: Double) -> TrendPoint? {
        let half: Double = switch step {
        case .day: 0
        case .week: 3
        case .month: 15
        }
        return points.filter { $0.value != nil }.min { abs(Double($0.day) + half - day) < abs(Double($1.day) + half - day) }
    }
}

extension Pages {
    /// Every measure that has data in the last 14 months. `now` on the watch's clock.
    public func trends(now: Double) throws -> [Trend] {
        let today = Clock.day(of: now)
        var reading = try TrendReading(self, from: today - 430, through: today)
        return try TrendMeasure.allCases.compactMap { measure in
            try Self.trend(measure, reading.values(measure))
        }
    }

    /// The line of one measure up to the day `ending`. Nil when the span holds nothing of it.
    public func trend(_ measure: TrendMeasure, span: TrendSpan, ending: Int) throws -> TrendLine? {
        let first: Int
        switch span {
        case .month: first = ending - 29
        case .halfYear: first = Days.monday(ending) - 25 * 7
        case .year: first = Days.monday(ending) - 51 * 7
        case .all:
            guard let held = try store.holdings().first?.daysSince1970, held <= ending else { return nil }
            first = held
        }
        // The same length again, and a year for the usual band.
        let from = span == .all ? first : min(2 * first - ending - 1, ending - 372)
        var reading = try TrendReading(self, from: from, through: ending)
        let values = try reading.values(measure)
        let shown = values.filter { $0.day >= first }
        guard !shown.isEmpty else { return nil }

        var step: TrendStep = span == .month ? .day : .week
        if measure == .load { step = .week }
        if span == .all && ending - first > 104 * 7 { step = .month }
        var line = TrendLine(measure: measure, span: span, step: step, days: first...ending, points: [])
        // Everything begins with the first value there is.
        let start = Days.start(of: span == .all ? shown[0].day : first, step)
        line.points = Self.points(shown, measure, step: step, from: start, through: ending)

        if !(measure.isActivity && step == .day) {
            let year = values.filter { $0.day > ending - 365 }
            if year.count >= (measure == .load ? 2 : 14) {
                let parts = step == .day ? year.map(\.value)
                    : Self.points(year, measure, step: .week, from: Days.monday(year[0].day), through: ending).compactMap(\.value)
                if parts.count >= 2 {
                    let ordered = parts.sorted()
                    line.usual = Change.quantile(ordered, 0.1)...Change.quantile(ordered, 0.9)
                }
            }
        }
        line.average = Self.average(shown, measure)
        if span != .all {
            let earlier = values.filter { $0.day < first && $0.day >= 2 * first - ending - 1 }
            line.before = Self.average(earlier, measure)
        }
        let higher = measure.higherIsBetter ?? true
        let ordered = shown.sorted { higher ? $0.value < $1.value : $0.value > $1.value }
        if let best = ordered.last, !measure.isActivity || best.value > 0 { line.best = TrendDay(day: best.day, value: best.value) }
        if let worst = ordered.first, !measure.isActivity { line.worst = TrendDay(day: worst.day, value: worst.value) }
        if measure == .sleep { line.stages = try reading.stages(from: first) }
        if measure == .load { line.optimal = reading.optimal }
        if measure == .steps, let newest = reading.newestDay { line.goal = try store.day(newest)?.stepGoal }
        return line
    }

    /// The headline of a measure from its values, oldest first.
    static func trend(_ measure: TrendMeasure, _ values: [TrendValue]) -> Trend? {
        guard let first = values.first, let last = values.last else { return nil }
        // What is compared: the newest entries, and the ones of the year before them.
        let entries: [TrendValue], recent: Int
        if measure.isActivity {
            // Whole weeks counted back from the newest day.
            entries = stride(from: last.day, through: first.day + 6, by: -7).map { end in
                let week = values.reversed().drop { $0.day > end }.prefix { $0.day > end - 7 }
                return TrendValue(day: end, value: week.reduce(0) { $0 + $1.value })
            }.reversed()
            recent = min(4, entries.count)
        } else {
            entries = values
            recent = switch measure {
            case .load: min(4, values.count)
            case .vo2Max: values.count { $0.day > last.day - 28 }
            default: min(7, values.count)
            }
        }
        let value = recent > 0 ? mean(entries.suffix(recent).map(\.value)) : mean(values.map(\.value)) * 7
        var result = Trend(measure: measure, value: value, day: last.day, series: Self.thumbnail(values, measure))
        guard recent > 0 else { return result }
        let start = entries[entries.count - recent].day
        let before = entries.dropLast(recent).filter { $0.day >= start - 365 }.map(\.value)
        // Fourteen days of values: weeks and the scattered VO2 max count by the time they span.
        let isEnough = switch measure {
        case .load: values.count >= 2 && last.day - first.day >= 14
        case .vo2Max: before.count >= 2 && last.day - first.day >= 14
        default: values.count >= 14
        }
        guard isEnough, !before.isEmpty else { return result }
        let change = Change(recent: entries.suffix(recent).map(\.value), before: before, floor: measure.floor)
        result.usual = change.usual
        result.isReal = change.isReal
        if change.isReal, let higher = measure.higherIsBetter {
            result.verdict = (value > change.usual) == higher ? .good : .bad
        }
        return result
    }

    private static func thumbnail(_ values: [TrendValue], _ measure: TrendMeasure) -> [Double?] {
        guard let first = values.first?.day, let last = values.last?.day else { return [] }
        // What counts by the week is drawn by the week; the rest by fewer days while little is known.
        let width = measure.isActivity || measure == .load ? 7 : min(7, (last - first + 26) / 26)
        let count = min(26, (last - first) / width + 1)
        var sums = [(sum: Double, count: Int)](repeating: (0, 0), count: count)
        for value in values {
            let back = (last - value.day) / width
            if back < count { sums[count - 1 - back] = (sums[count - 1 - back].sum + value.value, sums[count - 1 - back].count + 1) }
        }
        return sums.map { $0.count == 0 ? nil : $0.sum / Double($0.count) * (measure.isActivity ? 7 : 1) }
    }

    private static func points(_ values: [TrendValue], _ measure: TrendMeasure, step: TrendStep, from: Int,
                               through: Int) -> [TrendPoint] {
        var result: [TrendPoint] = []
        var day = from, next = 0
        while next < values.count, values[next].day < from { next += 1 }
        while day <= through {
            let end = Days.next(day, step)
            var sum = 0.0, count = 0, lows: [Double] = [], highs: [Double] = []
            while next < values.count, values[next].day < end {
                sum += values[next].value
                count += 1
                if let low = values[next].lowest { lows.append(low) }
                if let high = values[next].highest { highs.append(high) }
                next += 1
            }
            var point = TrendPoint(day: day)
            if count > 0 {
                point.value = measure.isActivity ? sum : sum / Double(count)
                if measure == .sleep {
                    point.lowest = lows.isEmpty ? nil : mean(lows)
                    point.highest = highs.isEmpty ? nil : mean(highs)
                } else {
                    point.lowest = lows.min()
                    point.highest = highs.max()
                }
            }
            result.append(point)
            day = end
        }
        return result
    }

    /// Activities count by the week, over all days; load is a week's value already.
    private static func average(_ values: [TrendValue], _ measure: TrendMeasure) -> Double? {
        guard !values.isEmpty else { return nil }
        return mean(values.map(\.value)) * (measure.isActivity ? 7 : 1)
    }

    private static func mean(_ values: [Double]) -> Double { values.reduce(0, +) / Double(values.count) }
}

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
    /// The newest day record of the span.
    let newestDay: LocalDay?
    /// The day that is still going on, whose totals say little.
    let unfinished: Int?
    private let pages: Pages
    private var offsetsRead: ClockOffsets?
    private var nightsRead: [NightFacts]?
    private var activitiesRead: [(day: Int, activity: ActivitySummary)]?
    private(set) var optimal: ClosedRange<Int>?

    init(_ pages: Pages, from: Int, through: Int) throws {
        (self.pages, store) = (pages, pages.store)
        (self.from, self.through) = (from, through)
        // The day after the span too: it tells whether the last one is over.
        let ends = try store.clocks(from: LocalDay(daysSince1970: through - 30), through: LocalDay(daysSince1970: through + 1))
        newestDay = ends.last { $0.day.daysSince1970 <= through }?.day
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
                case .sleep:
                    let midnight = day * 86400 - night.utcOffset
                    return TrendValue(day: day, value: Double(night.asleepMinutes), lowest: Double(night.start - midnight) / 60,
                                      highest: Double(night.end - midnight) / 60)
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
            optimal = weeks.last?.optimal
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

    static func start(of day: Int, _ step: TrendStep) -> Int {
        switch step {
        case .day: day
        case .week: monday(day)
        case .month: month(day)
        }
    }

    static func next(_ start: Int, _ step: TrendStep) -> Int {
        switch step {
        case .day: start + 1
        case .week: start + 7
        case .month: month(start + 32)
        }
    }
}
