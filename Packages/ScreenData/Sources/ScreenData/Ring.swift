import Foundation

public enum Measure: String, CaseIterable, Sendable {
    case heart, energy, stress, steps

    /// Where a value sits between the shortest and the longest bar.
    public func height(_ value: Float) -> Float {
        switch self {
        case .heart: min(max((value - 40) / 125, 0.02), 1)
        case .energy, .stress: min(max(value / 100, 0.02), 1)
        // Steps in five minutes; the root keeps a stroll visible beside a run.
        case .steps: min(max(value, 0) / 480, 1).squareRoot()
        }
    }
}

public enum SleepStage: Int, CaseIterable, Sendable {
    case awake, light, dreaming, deep
}

/// What a person did, as far as the screens tell kinds apart.
public enum Doing: String, Sendable {
    case hiking, running, walking, cycling, swimming, strength, other

    public init(sport: String) {
        self = switch sport {
        case "running": .running
        case "cycling": .cycling
        case "swimming": .swimming
        case "walking": .walking
        case "hiking", "mountaineering": .hiking
        case "training", "fitness_equipment": .strength
        default: .other
        }
    }
}

/// A stretch of time on the watch's clock.
public struct Stretch<Kind: Equatable & Sendable>: Equatable, Sendable {
    public var kind: Kind
    public var start: Double
    public var end: Double

    public init(_ kind: Kind, _ start: Double, _ end: Double) {
        (self.kind, self.start, self.end) = (kind, start, end)
    }

    public var length: Double { end - start }
    public var middle: Double { (start + end) / 2 }
    func contains(_ minute: Double) -> Bool { minute >= start && minute < end }

    /// The part between two moments, counted from the first of them.
    func part(from: Double, to: Double) -> Stretch? {
        let a = max(start, from), b = min(end, to)
        return b > a ? Stretch(kind, a - from, b - from) : nil
    }

    /// All of it, counted from `from`, if any of it lies between two moments.
    func whole(from: Double, to: Double) -> Stretch? {
        start < to && end > from ? Stretch(kind, start - from, end - from) : nil
    }
}

/// One sixteenth of the ring, ready to draw. Times are minutes from its start.
public struct RingPiece: Equatable, Sendable {
    /// Nine bars of ten minutes, 0 to 1; nil where the watch said nothing.
    public var bars: [Float?]
    /// Nights and activities that reach into it, whole: they may begin before it and end after it.
    public var nights: [RingNight]
    public var doing: [Stretch<Doing>]
    public var daylight: [Stretch<Bool>]
}

/// The night that ended on a day.
public enum NightOfDay: Equatable, Sendable {
    /// Nothing is known, so nothing is said.
    case none
    case slept(Slept)
    /// The watch lay somewhere between these times.
    case notWorn(from: Double, to: Double)

    public struct Slept: Equatable, Sendable {
        public var start: Double
        public var end: Double
        public var stages: [Stretch<SleepStage>]
        public var asleep: Double
        public var score: Int?

        public init(start: Double, end: Double, stages: [Stretch<SleepStage>], asleep: Double, score: Int?) {
            (self.start, self.end, self.stages, self.asleep, self.score) = (start, end, stages, asleep, score)
        }

        public func minutes(_ stage: SleepStage) -> Double {
            stages.reduce(0) { $1.kind == stage ? $0 + $1.length : $0 }
        }
    }
}

/// Seven days of the ring in steps of five minutes.
public struct RingWeek: Equatable, Sendable {
    public static let step = 5
    static let perDay = 1440 / step
    static let count = perDay * 7

    var first: Int
    /// Not a number where nothing was read.
    var heart = [Float](repeating: .nan, count: count)
    var energy = [Float](repeating: .nan, count: count)
    var stress = [Float](repeating: .nan, count: count)
    var steps = [Float](repeating: .nan, count: count)
    /// Running totals of the day at the end of each step.
    var stepsSoFar = [Float](repeating: 0, count: count)
    var floorsSoFar = [Float](repeating: 0, count: count)
    var caloriesSoFar = [Float](repeating: 0, count: count)
    var sleep: [NightOfDay.Slept] = [] { didSet { arcs = sleep.map(RingNight.init) } }
    private(set) var arcs: [RingNight] = []
    var doing: [Stretch<Doing>] = []
    var daylight: [Stretch<Bool>] = []
    var nights = [NightOfDay](repeating: .none, count: 7)
    /// What the body burns in a day at rest.
    var resting = [Float](repeating: 0, count: 7)

    init(first: Int) { self.first = first }

    // Not a number equals nothing, itself included; bit patterns do.
    public static func == (a: Self, b: Self) -> Bool {
        func same(_ x: [Float], _ y: [Float]) -> Bool { x.elementsEqual(y) { $0.bitPattern == $1.bitPattern } }
        return a.first == b.first && same(a.heart, b.heart) && same(a.energy, b.energy) && same(a.stress, b.stress)
            && same(a.steps, b.steps) && same(a.stepsSoFar, b.stepsSoFar) && same(a.floorsSoFar, b.floorsSoFar)
            && same(a.caloriesSoFar, b.caloriesSoFar) && a.sleep == b.sleep && a.doing == b.doing
            && a.daylight == b.daylight && a.nights == b.nights && a.resting == b.resting
    }

    func values(_ measure: Measure) -> [Float] {
        switch measure {
        case .heart: heart
        case .energy: energy
        case .stress: stress
        case .steps: steps
        }
    }
}

/// Everything the ring shows, as far back as it has been turned.
public struct Ring: Equatable, Sendable {
    public internal(set) var weeks: [Int: RingWeek] = [:]
    /// The oldest and the newest reading. Nil: the watch has said nothing yet.
    public internal(set) var range: ClosedRange<Double>?
    /// The newest reading of each measure.
    public internal(set) var newest: [Measure: Float] = [:]

    public init() {}

    static func week(_ day: Int) -> Int { Int((Double(day) / 7).rounded(.down)) }

    private func slot(_ minute: Double) -> (week: RingWeek, index: Int)? {
        let day = Clock.day(of: minute)
        guard let week = weeks[Self.week(day)] else { return nil }
        let index = Int(minute - Double(week.first) * 1440) / RingWeek.step
        return index >= 0 && index < RingWeek.count ? (week, index) : nil
    }

    public func value(_ measure: Measure, at minute: Double) -> Float? {
        if let range, minute > range.upperBound - 5, let value = newest[measure] { return value }
        return reading(measure, at: minute)
    }

    /// What was read in the five minutes around a moment.
    func reading(_ measure: Measure, at minute: Double) -> Float? {
        guard let (week, index) = slot(minute) else { return nil }
        let value = week.values(measure)[index]
        return value.isNaN ? nil : value
    }

    /// The newest reading of a measure and when it was made, to five minutes.
    public func last(_ measure: Measure, after earliest: Double) -> (value: Float, minute: Double)? {
        guard let range, let value = newest[measure] else { return nil }
        var minute = range.upperBound
        while minute > earliest {
            if let (week, index) = slot(minute), !week.values(measure)[index].isNaN { return (value, minute) }
            minute -= Double(RingWeek.step)
        }
        return nil
    }

    /// What was done between two moments, whole.
    public func doing(from: Double, to: Double) -> [Stretch<Doing>] {
        Set([from, to].map { Self.week(Clock.day(of: $0)) }).sorted().flatMap { weeks[$0]?.doing ?? [] }
            .filter { $0.end > from && $0.start < to }
    }

    /// Whether the watch was on the wrist: it read something within these ten minutes.
    public func isWorn(at minute: Double) -> Bool {
        guard let range, minute > range.lowerBound - 5, let (week, index) = slot(minute) else { return false }
        if minute > range.upperBound - 10 { return true }
        let pair = index / 2 * 2
        return (pair...pair + 1).contains {
            !week.heart[$0].isNaN || !week.energy[$0].isNaN || !week.stress[$0].isNaN
        }
    }

    public func stage(at minute: Double) -> SleepStage? {
        guard let week = slot(minute)?.week, let night = week.sleep.first(where: { $0.start <= minute && minute < $0.end })
        else { return nil }
        return night.stages.first { $0.contains(minute) }?.kind
    }

    public func doing(at minute: Double) -> Doing? { slot(minute)?.week.doing.first { $0.contains(minute) }?.kind }

    public func isLight(at minute: Double) -> Bool { slot(minute)?.week.daylight.contains { $0.contains(minute) } ?? false }

    /// Whether the sun came up or went down within five minutes.
    public func sunEdge(at minute: Double) -> (isRise: Bool, minute: Double)? {
        guard let days = slot(minute)?.week.daylight else { return nil }
        for day in days {
            if abs(day.start - minute) < 5 { return (true, day.start) }
            if abs(day.end - minute) < 5 { return (false, day.end) }
        }
        return nil
    }

    public func piece(_ piece: Int, day: Int, measure: Measure) -> RingPiece {
        var result = RingPiece(bars: Array(repeating: nil, count: 9), nights: [], doing: [], daylight: [])
        guard let week = weeks[Self.week(day)] else { return result }
        let from = Double(day * 1440 + piece * RingLayout.pieceLength), to = from + Double(RingLayout.pieceLength)
        let first = (day - week.first) * RingWeek.perDay + piece * RingLayout.pieceLength / RingWeek.step
        let values = week.values(measure)
        for bar in 0..<9 {
            let pair = [values[first + bar * 2], values[first + bar * 2 + 1]].filter { !$0.isNaN }
            guard !pair.isEmpty else { continue }
            result.bars[bar] = measure.height(pair.reduce(0, +) / Float(pair.count))
        }
        result.nights = week.arcs.filter { $0.start < to && $0.end > from }.map { $0.moved(to: from) }
        result.doing = week.doing.compactMap { $0.whole(from: from, to: to) }
        result.daylight = week.daylight.compactMap { $0.part(from: from, to: to) }
        return result
    }

    /// What gets a sign on the ring: nights, and activities of at least an hour and a half.
    public func signs(near minute: Double) -> [Stretch<Doing?>] {
        let day = Clock.day(of: minute)
        var found: [Stretch<Doing?>] = []
        for key in Set([Self.week(day - 1), Self.week(day), Self.week(day + 1)]) {
            guard let week = weeks[key] else { continue }
            found += week.sleep.map { Stretch(nil, $0.start, $0.end) }
            found += week.doing.filter { $0.length >= 90 }.map { Stretch($0.kind, $0.start, $0.end) }
        }
        return found.filter { abs($0.middle - minute) < 1500 }
            .reduce(into: []) { list, sign in if !list.contains(sign) { list.append(sign) } }
            .sorted { $0.start < $1.start }
    }

    public func night(of day: Int) -> NightOfDay {
        guard let week = weeks[Self.week(day)] else { return .none }
        return week.nights[day - week.first]
    }
}

/// The sheet under the ring: one day up to a moment.
public struct DaySoFar: Equatable, Sendable {
    public var steps: Int
    /// Steps of each hour.
    public var hours: [Float]
    public var floors: Int
    public var calories: Int?
    public var night: NightOfDay
}

extension Ring {
    public func daySoFar(at minute: Double) -> DaySoFar? {
        guard let (week, index) = slot(minute) else { return nil }
        let start = index / RingWeek.perDay * RingWeek.perDay
        var hours = [Float](repeating: 0, count: 24)
        for i in start...index where !week.steps[i].isNaN { hours[(i - start) * RingWeek.step / 60] += week.steps[i] }
        let resting = week.resting[index / RingWeek.perDay] * Float(Clock.ofDay(minute) / 1440)
        return DaySoFar(
            steps: Int(week.stepsSoFar[index]), hours: hours, floors: Int(week.floorsSoFar[index]),
            calories: resting > 0 ? Int(resting + week.caloriesSoFar[index]) : nil,
            night: week.nights[index / RingWeek.perDay])
    }
}

extension Ring {
    /// The first three measures this watch gives. Heart and steps always exist.
    public var measures: [Measure] {
        func has(_ measure: Measure) -> Bool { weeks.values.contains { !$0.values(measure).allSatisfy(\.isNaN) } }
        return Array((weeks.isEmpty ? Measure.allCases : Measure.allCases.filter {
            $0 == .heart || $0 == .steps || newest[$0] != nil || has($0)
        }).prefix(3))
    }
}
