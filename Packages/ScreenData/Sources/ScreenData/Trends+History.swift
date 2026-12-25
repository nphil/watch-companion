import Foundation
import WatchStore

/// One column of the years: a calendar month. The first begins with the history, and the last one ends today: a month
/// younger than 15 days says little, so until then it stays with the month before.
public struct TrendMonth: Equatable, Sendable, Identifiable {
    /// Years times twelve plus the month from 0.
    public var id: Int
    public var days: ClosedRange<Int>

    public var year: Int { id / 12 }
    public var isJanuary: Bool { id % 12 == 0 }
    var middle: Double { Double(days.lowerBound + days.upperBound) / 2 }

    static func all(_ days: ClosedRange<Int>) -> [TrendMonth] {
        var months: [TrendMonth] = [], day = days.lowerBound
        while day <= days.upperBound {
            let next = Days.nextMonth(Days.month(day)), (year, month) = ActivityLog.month(of: day)
            months.append(TrendMonth(id: year * 12 + month, days: day...min(next - 1, days.upperBound)))
            day = next
        }
        if months.count > 1, let last = months.last, last.days.count < 15 {
            months.removeLast()
            months[months.count - 1].days = months[months.count - 1].days.lowerBound...last.days.upperBound
        }
        return months
    }
}

/// What a measure was in one month, against the twelve months before it.
public struct TrendMark: Equatable, Sendable {
    public var value: Double
    /// For energy, where `value` is the highest charge of the days, the lowest one.
    public var lowest: Double?
    /// The value minus the usual one; nil while less than four weeks are known before the month.
    public var change: Double?
    /// How far from the usual chance alone brings it.
    public var reach: Double?

    public init(value: Double, lowest: Double? = nil, change: Double? = nil, reach: Double? = nil) {
        (self.value, self.lowest, self.change, self.reach) = (value, lowest, change, reach)
    }

    /// The change in steps of that: beyond 1 it is real.
    public var place: Double? { if let change, let reach { change / reach } else { nil } }
    public var isReal: Bool { abs(place ?? 0) > 1 }
    /// Where the value counts as usual.
    public var usual: ClosedRange<Double>? {
        if let change, let reach { value - change - reach...value - change + reach } else { nil }
    }
}

/// One point of a line, for one or more days.
public struct TrendStop: Equatable, Sendable {
    public var days: ClosedRange<Int>
    /// Nil where nothing is known of these days.
    public var value: Double?
    public var lowest: Double?
    /// Where such points lay in the twelve months before; for load, the band the watch calls optimal.
    public var usual: ClosedRange<Double>?

    /// In days since 1970, a day's own middle being its whole number.
    public var middle: Double { Double(days.lowerBound + days.upperBound) / 2 }
}

/// A stretch of time beside others of its length.
public struct TrendPeriod: Equatable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable { case shown, before, yearBefore, year(Int) }

    public var kind: Kind
    public var value: Double
    public var lowest: Double?

    public var id: Kind { kind }
}

/// One measure over all days, summed ahead, so that a finger only looks things up.
public struct TrendCourse: Sendable, Identifiable {
    public let measure: TrendMeasure
    /// One for each month of the history; nil without a value.
    public private(set) var marks: [TrendMark?] = []
    /// The day of the first element of each list.
    let first: Int
    /// A value for each day, not a number where there is none. What counts by the week holds, on every day, the week up
    /// to it; load the week it is in; VO2 max the last one measured.
    let values: [Double]
    private var sums: [Double], counts: [Int]
    private var lows: (sums: [Double], counts: [Int])?
    /// For load: the watch's band on each day.
    private var optimal: [ClosedRange<Double>?] = []

    public var id: TrendMeasure { measure }

    init?(_ measure: TrendMeasure, days: ClosedRange<Int>, values known: [TrendValue], optimal bands: [Int: ClosedRange<Int>] = [:]) {
        guard !known.isEmpty else { return nil }
        var values = [Double](repeating: .nan, count: days.count), lowest = values
        func fill(_ value: Double, _ span: Range<Int>) {
            for day in span.clamped(to: days.lowerBound..<days.upperBound + 1) { values[day - days.lowerBound] = value }
        }
        switch measure {
        case .load:
            optimal = Array(repeating: nil, count: days.count)
            for week in known {
                fill(week.value, week.day..<week.day + 7)
                guard let band = bands[week.day] else { continue }
                for day in (week.day..<week.day + 7).clamped(to: days.lowerBound..<days.upperBound + 1) {
                    optimal[day - days.lowerBound] = Double(band.lowerBound)...Double(band.upperBound)
                }
            }
        case .vo2Max:
            // It holds until the next one, but not for ever.
            for (index, value) in known.enumerated() {
                fill(value.value, value.day..<min(value.day + 60, index + 1 < known.count ? known[index + 1].day : .max))
            }
        default:
            for value in known where days.contains(value.day) {
                values[value.day - days.lowerBound] = measure == .energy ? value.highest ?? value.value : value.value
                if measure == .energy, let low = value.lowest { lowest[value.day - days.lowerBound] = low }
            }
        }
        guard values.contains(where: { !$0.isNaN }) else { return nil }
        (sums, counts) = Self.summed(values)
        if measure == .energy { lows = Self.summed(lowest) }
        if measure.isActivity {
            let days = values
            for i in days.indices where !days[i].isNaN {
                values[i] = days[max(0, i - 6)...i].reduce(0) { $1.isNaN ? $0 : $0 + $1 }
            }
        }
        (self.measure, first, self.values) = (measure, days.lowerBound, values)
    }

    private static func summed(_ values: [Double]) -> ([Double], [Int]) {
        var sums = [0.0], counts = [0]
        sums.reserveCapacity(values.count + 1)
        counts.reserveCapacity(values.count + 1)
        for value in values {
            sums.append(sums[sums.count - 1] + (value.isNaN ? 0 : value))
            counts.append(counts[counts.count - 1] + (value.isNaN ? 0 : 1))
        }
        return (sums, counts)
    }

    /// The average of these days, for activities by the week. Nil without a value in them.
    public func average(_ days: ClosedRange<Int>) -> (value: Double, lowest: Double?)? {
        let from = min(max(days.lowerBound - first, 0), values.count), to = min(max(days.upperBound + 1 - first, from), values.count)
        let count = counts[to] - counts[from]
        guard count > 0 else { return nil }
        // Less than a week is not stretched to one.
        let value = (sums[to] - sums[from]) / (measure.isActivity ? max(Double(count) / 7, 1) : Double(count))
        guard let lows, lows.counts[to] > lows.counts[from] else { return (value, nil) }
        return (value, (lows.sums[to] - lows.sums[from]) / Double(lows.counts[to] - lows.counts[from]))
    }

    /// The values there are in the twelve months before a day.
    private func year(before day: Int) -> [Double] {
        values[max(0, day - 365 - first)..<max(0, day - first)].filter { !$0.isNaN }
    }

    mutating func mark(_ months: [TrendMonth]) {
        marks = months.map { month in
            guard let (value, lowest) = average(month.days) else { return nil }
            var mark = TrendMark(value: value, lowest: lowest)
            let before = year(before: month.days.lowerBound)
            let recent = values[month.days.lowerBound - first...month.days.upperBound - first].filter { !$0.isNaN }
            guard before.count >= 28, !recent.isEmpty else { return mark }
            let change = Change(recent: recent, before: before, floor: measure.floor)
            // A month cuts through weeks: up to a usual week more or less falls into it by the calendar alone.
            let cut = measure.isActivity ? change.usual * 7 / Double(month.days.count) : 0
            (mark.change, mark.reach) = (value - change.usual, max(change.reach, cut))
            return mark
        }
    }

    /// The whole line, a point for each day, week or month. Weeks are counted back from the last day.
    public func stops(_ step: TrendStep, months: [TrendMonth]) -> [TrendStop] {
        guard let start = values.firstIndex(where: { !$0.isNaN }), let end = values.lastIndex(where: { !$0.isNaN }) else { return [] }
        let known = first + start...first + end
        var stops: [TrendStop]
        switch step {
        case .day: stops = known.map { stop($0...$0, isWhole: false) }
        case .week:
            stops = stride(from: first + values.count - 1, through: known.lowerBound + 6, by: -7)
                .map { stop($0 - 6...$0, isWhole: false) }.reversed()
        case .month: stops = months.filter { $0.days.overlaps(known) }.map { stop($0.days, isWhole: true) }
        }
        while stops.last?.value == nil, !stops.isEmpty { stops.removeLast() }
        if measure == .load {
            for i in stops.indices { stops[i].usual = optimal[Int(stops[i].middle) - first] }
        } else {
            addUsual(to: &stops, step, months)
        }
        return stops
    }

    private func stop(_ days: ClosedRange<Int>, isWhole: Bool) -> TrendStop {
        // A week of what counts by the week is the one its last day tells.
        let last = values[days.upperBound - first]
        if !isWhole, measure.isActivity || measure == .load, !last.isNaN { return TrendStop(days: days, value: last) }
        let average = average(days)
        return TrendStop(days: days, value: average?.value, lowest: average?.lowest)
    }

    /// The middle 80 percent of the points in the twelve months before each month, sliding from one month to the next.
    private func addUsual(to stops: inout [TrendStop], _ step: TrendStep, _ months: [TrendMonth]) {
        let least = switch step {
        case .day: 28
        case .week: 6
        case .month: 4
        }
        var from = 0, to = 0
        let bands: [ClosedRange<Double>?] = months.map { month in
            while to < stops.count, stops[to].days.upperBound < month.days.lowerBound { to += 1 }
            while from < to, stops[from].days.lowerBound < month.days.lowerBound - 366 { from += 1 }
            let ordered = stops[from..<to].compactMap(\.value).sorted()
            guard ordered.count >= least else { return nil }
            return Change.quantile(ordered, 0.1)...Change.quantile(ordered, 0.9)
        }
        var next = 0
        for i in stops.indices {
            let middle = stops[i].middle
            while next < months.count, months[next].middle <= middle { next += 1 }
            let after = min(next, months.count - 1), before = max(next - 1, 0)
            guard let b = bands[after] else { continue }
            guard let a = bands[before] else {
                if months[after].days.contains(Int(middle)) { stops[i].usual = b }
                continue
            }
            let share = after == before ? 0 : (middle - months[before].middle) / (months[after].middle - months[before].middle)
            stops[i].usual = a.lowerBound + (b.lowerBound - a.lowerBound) * share
                ... a.upperBound + (b.upperBound - a.upperBound) * share
        }
    }

    /// The scale for these points: a little room around them, and never so close that nothing looks like much.
    public func scale(_ stops: ArraySlice<TrendStop>, fromZero: Bool) -> ClosedRange<Double> {
        scale(stops.lazy.flatMap { [$0.value, $0.lowest, $0.usual?.lowerBound, $0.usual?.upperBound] }, fromZero: fromZero)
    }

    /// One scale for periods beside each other.
    public func scale(_ periods: [TrendPeriod], usual: ClosedRange<Double>?) -> ClosedRange<Double> {
        scale(periods.flatMap { [$0.value, $0.lowest] } + [usual?.lowerBound, usual?.upperBound], fromZero: false)
    }

    private func scale(_ values: some Sequence<Double?>, fromZero: Bool) -> ClosedRange<Double> {
        var low = Double.infinity, high = -Double.infinity
        for case let value? in values { (low, high) = (min(low, value), max(high, value)) }
        guard low <= high else { return 0...1 }
        let least = measure.floor * 8
        if high - low < least { (low, high) = ((low + high - least) / 2, (low + high + least) / 2) }
        let room = (high - low) * 0.1
        return fromZero ? 0...high + room : max(0, low - room)...high + room
    }
}

/// All measures over all months, read once.
public struct TrendHistory: Sendable {
    public let days: ClosedRange<Int>
    public let months: [TrendMonth]
    /// Those that have data.
    public let courses: [TrendCourse]
    /// The measures that had really changed in each month, in the order of `courses`.
    public let changed: [[TrendMeasure]]
    /// Nothing worn on the body has a usual value yet.
    public let isShort: Bool

    init(days: ClosedRange<Int>, courses: [TrendCourse]) {
        let months = TrendMonth.all(days)
        var marked = courses
        marked.withUnsafeMutableBufferPointer { courses in
            nonisolated(unsafe) let courses = courses
            DispatchQueue.concurrentPerform(iterations: courses.count) { courses[$0].mark(months) }
        }
        (self.days, self.months, self.courses) = (days, months, marked)
        changed = months.indices.map { month in marked.filter { $0.marks[month]?.isReal == true }.map(\.measure) }
        isShort = !marked.contains { course in
            !course.measure.isActivity && course.measure != .load && course.measure != .vo2Max
                && course.marks.contains { $0?.change != nil }
        }
    }

    /// The moment a place among the months stands for, in days since 1970 with a day's middle at its whole number: 2.5 is
    /// halfway through the third month.
    public func day(at place: Double) -> Double {
        let index = min(max(Int(place), 0), months.count - 1), days = months[index].days
        return Double(days.lowerBound) - 0.5 + min(max(place - Double(index), 0), 1) * Double(days.count)
    }

    /// The other way round.
    public func place(of day: Double) -> Double {
        let index = months.lastIndex { Double($0.days.lowerBound) - 0.5 <= day } ?? 0, days = months[index].days
        return Double(index) + min(max((day - Double(days.lowerBound) + 0.5) / Double(days.count), 0), 1)
    }

    /// A stretch of `count` months from `start`, the one before it and the same a year before, as far as the history
    /// goes; of the whole history its years, the newest first.
    public func periods(of course: TrendCourse, from start: Int, count: Int) -> [TrendPeriod] {
        func period(_ kind: TrendPeriod.Kind, _ from: Int, _ through: Int) -> TrendPeriod? {
            guard from >= 0, from <= through else { return nil }
            return course.average(months[from].days.lowerBound...months[through].days.upperBound)
                .map { TrendPeriod(kind: kind, value: $0.value, lowest: $0.lowest) }
        }
        if count == months.count, count > 12 {
            return Set(months.map(\.year)).sorted(by: >).compactMap { year in
                period(.year(year), months.firstIndex { $0.year == year } ?? 0, months.lastIndex { $0.year == year } ?? 0)
            }
        }
        let end = start + count - 1
        return [period(.shown, start, end), period(.before, start - count, end - count),
                count < 12 ? period(.yearBefore, start - 12, end - 12) : nil].compactMap(\.self)
    }
}

/// A measure's lines by day, week and month, for one page to look at.
public struct TrendLines: Sendable {
    public let course: TrendCourse
    private let days: [TrendStop], weeks: [TrendStop], months: [TrendStop]

    public init(_ course: TrendCourse, in history: TrendHistory) {
        self.course = course
        days = course.stops(.day, months: history.months)
        weeks = history.isShort ? [] : course.stops(.week, months: history.months)
        months = history.isShort ? [] : course.stops(.month, months: history.months)
    }

    public subscript(step: TrendStep) -> [TrendStop] {
        switch step {
        case .day: days
        case .week: weeks
        case .month: months
        }
    }

    /// The points between two moments, and `more` beyond each end.
    public func stops(_ step: TrendStep, from: Double, to: Double, more: Int = 0) -> ArraySlice<TrendStop> {
        let all = self[step]
        let first = all.partition { $0.middle >= from }, end = all.partition { $0.middle > to }
        return all[max(first - more, 0)..<min(max(end, first) + more, all.count)]
    }
}

extension [TrendStop] {
    /// The index of the first one for which it holds, in a list where it holds for all after that.
    fileprivate func partition(_ holds: (TrendStop) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if holds(self[middle]) { high = middle } else { low = middle + 1 }
        }
        return low
    }
}

/// What a value is made of: the stages of sleep, or the sports of a week.
public struct TrendPart: Equatable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable { case stage(SleepStage), sport(Doing) }

    public var kind: Kind
    public var value: Double
    /// Of the twelve months before; for stages only.
    public var usual: Double?

    public var id: Kind { kind }
}

extension Pages {
    /// Every measure over all years. `now` on the watch's clock. Nil without a single day.
    public func trendHistory(now: Double) throws -> TrendHistory? {
        let today = Clock.day(of: now)
        guard let first = try store.holdings().first?.daysSince1970, first <= today else { return nil }
        let days = first...today
        var reading = try TrendReading(self, from: first, through: today)
        var courses: [TrendCourse] = []
        for measure in TrendMeasure.allCases {
            var bands: [Int: ClosedRange<Int>] = [:]
            if measure == .load {
                let end = try (today + 1) * 86400 - offsetNow()
                for week in try store.trainingLoad(weeks: days.count / 7 + 1, before: end) {
                    bands[week.week.daysSince1970] = week.optimal
                }
            }
            if let course = TrendCourse(measure, days: days, values: try reading.values(measure), optimal: bands) {
                courses.append(course)
            }
        }
        return courses.isEmpty ? nil : TrendHistory(days: days, courses: courses)
    }

    /// The parts of a measure's average over some days, adding up to it (and the time awake). Empty for one that has none.
    public func trendParts(_ course: TrendCourse, days: ClosedRange<Int>) throws -> [TrendPart] {
        if course.measure == .sleep {
            let before = days.lowerBound - 365...days.lowerBound - 1
            guard let now = try stages(course, days) else { return [] }
            let usual = course.first <= days.lowerBound - 28 ? try stages(course, before) : nil
            return SleepStage.allCases.reversed().compactMap { stage in
                now[stage].map { TrendPart(kind: .stage(stage), value: $0, usual: usual?[stage]) }
            }
        }
        guard course.measure.isActivity, let average = course.average(days)?.value else { return [] }
        var sums: [Doing: Double] = [:]
        for row in try allRows() where days.contains(row.day) {
            let amount: Double = switch course.measure {
            case .activityTime: row.length
            case .activityDistance: row.distance ?? 0
            default: Double(row.climb ?? 0)
            }
            if amount > 0 { sums[row.doing, default: 0] += amount }
        }
        let all = sums.values.reduce(0, +)
        return sums.map { TrendPart(kind: .sport($0.key), value: $0.value / all * average) }.sorted { $0.value > $1.value }
    }

    /// Minutes of each stage in a night.
    private func stages(_ course: TrendCourse, _ days: ClosedRange<Int>) throws -> [SleepStage: Double]? {
        let reading = try TrendReading(self, from: days.lowerBound, through: days.upperBound)
        guard let asleep = course.average(days)?.value, let shares = try reading.stages(from: days.lowerBound) else { return nil }
        let share = 1 - (shares[.awake] ?? 0)
        return share > 0 ? shares.mapValues { $0 / share * asleep } : nil
    }
}

extension Words {
    /// A value and its unit apart, for beside the measure's name: ("52", "bpm"); ("7", "h"), ("12", "m"); ("8,421", "").
    public func figures(_ value: Double, of measure: TrendMeasure) -> [(number: String, unit: String)] {
        switch measure {
        case .sleep, .activityTime:
            let m = Int(value.rounded())
            return m < 60 ? [("\(m)", "min")] : [("\(m / 60)", "h"), ("\(m % 60)", "m")]
        case .activityDistance: return [(number(value / size(of: measure), places: 1), isImperial ? "mi" : "km")]
        case .activityClimb: return [(number(value / size(of: measure)), isImperial ? "ft" : "m")]
        case .vo2Max: return [(number(value, places: 1), "")]
        case .breathing: return [(number(value, places: 1), "/min")]
        case .restingHeart: return [(number(value), "bpm")]
        case .hrv: return [(number(value), "ms")]
        case .activeMinutes: return [(number(value), "min")]
        case .calories: return [(number(value), "cal")]
        case .oxygen: return [(number(value), "%")]
        case .sleepScore, .steps, .floors, .stress, .energy, .load: return [(number(value), "")]
        }
    }

    /// A difference beside a value that has its unit: "+3", "−0.4"; times keep theirs, "−27 min".
    public func difference(_ change: Double, of measure: TrendMeasure) -> String {
        let parts = figures(abs(change), of: measure), isTime = measure == .sleep || measure == .activityTime
        let text = parts.map { isTime ? "\($0.number)\u{A0}\($0.unit)" : $0.number }.joined(separator: "\u{A0}")
        return "\(change < 0 ? "−" : "+")\(text)"
    }

    /// The same against the usual, for the ear: "4 below usual", "27 minutes above usual".
    public func spoken(_ mark: TrendMark, of measure: TrendMeasure) -> String? {
        guard let change = mark.change else { return nil }
        guard mark.isReal else { return "usual" }
        let isTime = measure == .sleep || measure == .activityTime
        let size = isTime ? spokenValue(abs(change), of: measure) : figures(abs(change), of: measure)[0].number
        return "\(size) \(change < 0 ? "below" : "above") usual"
    }

    /// A value with its unit written out, for the ear: "48 beats per minute", "7 hours 47 minutes".
    public func spokenValue(_ value: Double, of measure: TrendMeasure) -> String {
        let places = measure == .breathing || measure == .vo2Max || measure == .activityDistance ? 1 : 0
        let amount = number(value / size(of: measure), places: places)
        let unit: String
        switch measure {
        case .sleep, .activityTime:
            let m = Int(value.rounded())
            let rest = "\(m % 60) \(m % 60 == 1 ? "minute" : "minutes")"
            return m < 60 ? rest : "\(m / 60) \(m < 120 ? "hour" : "hours") \(rest)"
        case .activityDistance: unit = isImperial ? "miles" : "kilometers"
        case .activityClimb: unit = isImperial ? "feet" : "meters"
        case .restingHeart: unit = "beats per minute"
        case .hrv: unit = "milliseconds"
        case .steps: unit = "steps"
        case .floors: unit = "floors"
        case .activeMinutes: unit = "minutes"
        case .calories: unit = "calories"
        case .breathing: unit = "breaths per minute"
        case .oxygen: unit = "percent"
        case .sleepScore, .stress, .energy, .load, .vo2Max: return amount
        }
        return "\(amount)\u{A0}\(unit)"
    }

    /// Round values for the scale of a graph, at most `count` of them, in the unit the iPhone is set to.
    public func ticks(_ scale: ClosedRange<Double>, of measure: TrendMeasure, count: Int) -> [(value: Double, text: String)] {
        let size = size(of: measure), low = scale.lowerBound / size, high = scale.upperBound / size
        let isTime = measure == .sleep || measure == .activityTime
        let steps: [Double] = isTime ? [15, 30, 60, 120, 240, 480, 960]
            : (-1...5).flatMap { power in [1, 2, 5].map { $0 * pow(10, Double(power)) } }
        guard let step = steps.first(where: { (high / $0).rounded(.down) - (low / $0).rounded(.up) < Double(count) }) else { return [] }
        return stride(from: (low / step).rounded(.up) * step, through: high, by: step).map { value in
            let text: String = if isTime {
                value.truncatingRemainder(dividingBy: 60) == 0 ? "\(Int(value) / 60) h"
                    : value < 60 ? length(value) : "\(Int(value) / 60):\(Int(value) % 60)"
            } else if value >= 1000, step >= 500 {
                "\(number(value / 1000, places: step == 500 ? 1 : 0))k"
            } else {
                number(value, places: step < 1 ? 1 : 0)
            }
            return (value * size, text)
        }
    }

    /// How much of a measure's own unit one of the shown ones is.
    private func size(of measure: TrendMeasure) -> Double {
        switch measure {
        case .activityDistance: isImperial ? 1609.344 : 1000
        case .activityClimb: isImperial ? 0.3048 : 1
        default: 1
        }
    }
}
