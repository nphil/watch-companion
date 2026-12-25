import Foundation
import WatchData
import WatchStore

/// One measure through a night.
public struct SleepStrip: Equatable, Sendable, Identifiable {
    public enum Kind: CaseIterable, Sendable {
        case heart, breathing, oxygen, stress, energy
    }

    public var kind: Kind
    /// One value for each `step` minutes from the start of the night, NaN where there was none.
    public var values: [Float]
    public var lowest: Double
    public var highest: Double
    public var average: Double
    /// From the first reading to the last.
    public var change: Double
    public var id: Kind { kind }

    public static let step = 5.0

    /// The reading nearest to so many minutes after the night began.
    public func value(after minutes: Double) -> Double? {
        let i = min(max(Int(minutes / Self.step), 0), values.count - 1)
        for away in 0..<4 {
            for j in [i - away, i + away] where values.indices.contains(j) && !values[j].isNaN { return Double(values[j]) }
        }
        return nil
    }
}

/// One part of the watch's score, 0 to 100.
public struct SleepPart: Equatable, Sendable, Identifiable {
    public enum Kind: CaseIterable, Sendable {
        case duration, deep, rem, light, awake, restlessness, recovery, quality
    }

    public var kind: Kind
    public var value: Int
    public var id: Kind { kind }

    static func all(of score: SleepScore?) -> [SleepPart] {
        guard let score else { return [] }
        return Kind.allCases.compactMap { kind in
            let value = switch kind {
            case .duration: score.duration
            case .deep: score.deep
            case .rem: score.rem
            case .light: score.light
            case .awake: score.awakeTime
            case .restlessness: score.restlessness
            case .recovery: score.recovery
            case .quality: score.quality
            }
            return value.flatMap { (0...100).contains($0) ? SleepPart(kind: kind, value: $0) : nil }
        }
    }
}

public struct SleepNight: Equatable, Sendable {
    public var slept: NightOfDay.Slept
    public var variability: Int?
    public var awakenings: Int?
    public var restlessMoments: Int?
    /// Degrees Celsius away from the person's own normal.
    public var skinTemperature: Double?
    public var parts: [SleepPart] = []
    /// Only what was measured.
    public var strips: [SleepStrip] = []

    public func stage(at minute: Double) -> SleepStage? {
        (slept.stages.last { $0.start <= minute } ?? slept.stages.first)?.kind
    }

    public func value(_ kind: SleepStrip.Kind, at minute: Double) -> Double? {
        strips.first { $0.kind == kind }?.value(after: minute - slept.start)
    }
}

/// Last night's heart rate variability on the person's own band, in milliseconds.
public struct SleepVariability: Equatable, Sendable {
    public var lastNight: Int
    public var weekAverage: Int?
    /// The balanced band.
    public var band: ClosedRange<Int>?
    public var status: HRVStatus?
    /// The 28 days that end with this one, the oldest first.
    public var line: [Int?]
}

/// Everything about one day's sleep.
public struct SleepPage: Equatable, Sendable {
    public var day: Int
    public var night: SleepNight?
    public var notWorn: ClosedRange<Double>?
    /// Local minutes.
    public var naps: [ClosedRange<Double>] = []
    /// Night and naps together, in minutes.
    public var asleep: Double = 0
    /// Minutes of sleep the watch wanted for this night.
    public var need: Int?
    public var usualNeed: Int?
    /// What it wants for the coming night; only on the newest day.
    public var nextNeed: Int?
    /// How much of the need of the last seven nights is missing, with at least five of them known.
    public var debt: Int?
    public var variability: SleepVariability?
    /// Minutes of each stage in the person's usual night; nil while too little is known.
    public var usual: [SleepStage: Double]?
}

/// When a person slept, over everything there is. Times of a day are minutes from the midnight that begins it, so an
/// evening before is negative.
public struct SleepHistory: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public var night: ClosedRange<Double>?
        public var asleep: Double = 0
        public var naps: [ClosedRange<Double>] = []
        /// Sleep of night and naps together, in minutes.
        public var total: Double = 0
        /// UTC seconds when the night began.
        var began: Int?
    }

    public var days: [Int: Day] = [:]
    public var first: Int?

    public static let empty = SleepHistory()

    init() {}

    init(_ marks: [NightMark]) {
        for mark in marks {
            let day = mark.day.daysSince1970, midnight = Double(day) * 1440
            let from = Clock.minute(mark.start, offset: mark.utcOffset) - midnight
            let to = from + Double(mark.end - mark.start) / 60
            var entry = days[day] ?? Day()
            entry.total += Double(mark.asleepMinutes)
            if mark.isNap {
                entry.naps.append(from...to)
            } else if entry.night.map({ to - from > $0.upperBound - $0.lowerBound }) ?? true {
                (entry.night, entry.asleep, entry.began) = (from...to, Double(mark.asleepMinutes), mark.start)
            }
            days[day] = entry
        }
        first = days.keys.min()
    }
}

/// How regular a person goes to bed and gets up.
public struct SleepRegularity: Equatable, Sendable {
    public struct Night: Equatable, Sendable, Identifiable {
        public var day: Int
        /// Minutes from the midnight that begins the day; nil without a night.
        public var slept: ClosedRange<Double>?
        public var id: Int { day }
    }

    /// Fourteen days, the oldest first.
    public var nights: [Night]
    /// The middle bedtime and wake-up time, minutes from midnight.
    public var bedtime: Double
    public var wake: Double
    /// How far they wander on average, in minutes.
    public var bedtimeSpread: Int
    public var wakeSpread: Int

    public static let length = 14
    static let least = 5

    /// Nil while there are too few nights to say anything.
    public init?(_ history: SleepHistory, upTo day: Int) {
        let nights = (day - Self.length + 1...day).map { Night(day: $0, slept: history.days[$0]?.night) }
        let slept = nights.compactMap(\.slept)
        guard slept.count >= Self.least else { return nil }
        // Every night is measured from its own midnight on the clock it was slept by, so going over midnight and
        // to another time zone moves nothing.
        func middle(_ values: [Double]) -> (Double, Int) {
            let ordered = values.sorted()
            let median = (ordered[(ordered.count - 1) / 2] + ordered[ordered.count / 2]) / 2
            let spread = values.reduce(0) { $0 + abs($1 - median) } / Double(values.count)
            return (median, Int(spread.rounded()))
        }
        self.nights = nights
        (bedtime, bedtimeSpread) = middle(slept.map(\.lowerBound))
        (wake, wakeSpread) = middle(slept.map(\.upperBound))
    }
}

extension Pages {
    static let debtNights = 7, debtNeeds = 5
    static let variabilityDays = 28
    /// A need said this long before a night began is still meant for it.
    private static let needHolds = 36 * 3600

    public func sleepHistory() throws -> SleepHistory {
        SleepHistory(try store.nightMarks())
    }

    /// `ring` says from when to when the watch was off, on a day without a night.
    public func sleep(on day: Int, history: SleepHistory, isNewest: Bool, ring: () throws -> Ring) throws -> SleepPage {
        var page = SleepPage(day: day)
        let entry = history.days[day]
        page.naps = (entry?.naps ?? []).map { $0.lowerBound + Double(day) * 1440...$0.upperBound + Double(day) * 1440 }
        page.asleep = entry?.total ?? 0
        if let night = try night(on: day) {
            page.night = try detail(night)
            let need = try need(before: night.start)
            (page.need, page.usualNeed) = (need?.tonightMinutes ?? need?.usualMinutes, need?.usualMinutes)
            if isNewest {
                page.nextNeed = try store.sleepNeed(from: night.end, to: night.end + Self.needHolds)?.tonightMinutes
            }
        } else if case .notWorn(let from, let to) = try ring().night(of: day) {
            page.notWorn = from...to
        }
        page.debt = try debt(upTo: day, history)
        page.variability = try variability(on: day, lastNight: page.night?.variability)
        page.usual = try usualStages(before: day)
        return page
    }

    private func need(before start: Int) throws -> SleepNeedRecord? {
        try store.sleepNeed(from: start - Self.needHolds, to: start + 1)
    }

    private func debt(upTo day: Int, _ history: SleepHistory) throws -> Int? {
        var missing = 0.0, count = 0
        for day in day - Self.debtNights + 1...day {
            guard let entry = history.days[day], let began = entry.began, let need = try need(before: began),
                  let minutes = need.tonightMinutes ?? need.usualMinutes else { continue }
            missing += Double(minutes) - entry.total
            count += 1
        }
        return count >= Self.debtNeeds ? max(Int(missing.rounded()), 0) : nil
    }

    private func detail(_ night: Night) throws -> SleepNight {
        let slept = Self.slept(night, ClockOffsets([], otherwise: night.utcOffset))
        var result = SleepNight(
            slept: slept, variability: night.hrv, awakenings: night.awakenings, restlessMoments: night.restlessMoments,
            skinTemperature: night.skinTemperatureDeviation, parts: SleepPart.all(of: night.parts))
        result.strips = try SleepStrip.Kind.allCases.compactMap { try strip($0, night) }
        return result
    }

    private func strip(_ kind: SleepStrip.Kind, _ night: Night) throws -> SleepStrip? {
        let metric: Metric = switch kind {
        case .heart: .heartRate
        case .breathing: .respiration
        case .oxygen: .spo2
        case .stress: .stress
        case .energy: .bodyBattery
        }
        let points = try store.samples(metric, from: night.start, to: night.end).filter { $0.value >= 0 }
        guard let first = points.first, let last = points.last else { return nil }
        let count = max(Int((Double(night.end - night.start) / 60 / SleepStrip.step).rounded(.up)), 1)
        var sums = [(sum: Float, count: Float)](repeating: (0, 0), count: count)
        var low = first.value, high = first.value, sum = 0.0
        for point in points {
            let i = min(Int(Double(point.time - night.start) / 60 / SleepStrip.step), count - 1)
            sums[i] = (sums[i].sum + Float(point.value), sums[i].count + 1)
            (low, high, sum) = (min(low, point.value), max(high, point.value), sum + point.value)
        }
        return SleepStrip(kind: kind, values: sums.map { $0.count == 0 ? .nan : $0.sum / $0.count }, lowest: low,
                          highest: high, average: sum / Double(points.count), change: last.value - first.value)
    }

    private func variability(on day: Int, lastNight: Int?) throws -> SleepVariability? {
        let records = try store.days(from: LocalDay(daysSince1970: day - Self.variabilityDays + 1),
                                     through: LocalDay(daysSince1970: day))
        var line = [Int?](repeating: nil, count: Self.variabilityDays)
        for record in records {
            line[record.day.daysSince1970 - day + Self.variabilityDays - 1] = record.hrv?.lastNight
        }
        let today = records.last.flatMap { $0.day.daysSince1970 == day ? $0.hrv : nil }
        guard let value = today?.lastNight ?? lastNight else { return nil }
        line[Self.variabilityDays - 1] = value
        var band: ClosedRange<Int>?
        if let low = today?.baselineLow, let high = today?.baselineHigh, low < high { band = low...high }
        let status = today?.status.flatMap { $0 == HRVStatus.none ? nil : $0 }
        return SleepVariability(lastNight: value, weekAverage: today?.weeklyAverage, band: band, status: status, line: line)
    }

    private func usualStages(before day: Int) throws -> [SleepStage: Double]? {
        let before = try (day - Self.usualDays..<day).compactMap { try night(on: $0) }.filter { !$0.stages.isEmpty }
            .map { Self.slept($0, ClockOffsets([], otherwise: $0.utcOffset)) }
        guard before.count >= 14 else { return nil }
        return Dictionary(uniqueKeysWithValues: SleepStage.allCases.map { stage in
            let lengths = before.map { $0.minutes(stage) }.sorted()
            return (stage, lengths[lengths.count / 2])
        })
    }
}
