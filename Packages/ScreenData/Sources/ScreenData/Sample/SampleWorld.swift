import Foundation
import WatchData

/// A made-up person near the mountains, over the four weeks before a moment. Everything is worked out
/// from the events below, so the numbers on every screen agree. Times are minutes from the midnight before `now`.
struct SampleWorld: Sendable {
    static let offset = -5 * 3600
    static let days = 30

    struct Outing: Sendable {
        var sport: Sport, name: String?
        var start: Double, end: Double
        /// Miles, feet.
        var miles: Double?, climb: Int?
        var heart: Int, highest: Int, calories: Int, steps: Double
        var hasRoute = false
        var length: Double { end - start }
    }

    struct Rest: Sendable {
        var start: Double, end: Double, score: Int, day: Int
        var stages: [(level: SleepLevel, start: Double, end: Double)] = []
        var variability: Int, breathing: Double, oxygen: Int
    }

    /// Unix seconds of the midnight that begins the last day.
    let midnight: Int
    let outings: [Outing]
    let nights: [Rest]
    /// One value for each five minutes from `first` on.
    let first = -(days - 1) * 1440
    private(set) var heart: [Double] = [], energy: [Double] = [], stress: [Double] = []
    private(set) var steps: [Double] = [], floors: [Double] = [], calories: [Double] = []
    let hike: Route

    func date(_ minute: Double) -> Date { Date(timeIntervalSince1970: Double(midnight) + minute * 60) }

    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Double { Double(day * 1440 + hour * 60 + minute) }

    /// `day`: days since 1970 of the last day.
    init(day: Int) {
        midnight = day * 86400 - Self.offset
        let at = Self.at
        outings = [
            Outing(sport: .hiking, name: "Walnut Creek loop", start: at(0, 8, 52), end: at(0, 14, 31), miles: 11.1,
                   climb: 2620, heart: 121, highest: 163, calories: 1890, steps: 24310, hasRoute: true),
            Outing(sport: .walking, name: "Evening walk", start: at(-1, 17, 10), end: at(-1, 17, 50), miles: 2.1,
                   climb: 90, heart: 98, highest: 117, calories: 168, steps: 4460),
            Outing(sport: .hiking, name: "Thistle Gap", start: at(-3, 9, 20), end: at(-3, 13, 5), miles: 7.2,
                   climb: 1740, heart: 118, highest: 158, calories: 1240, steps: 15800, hasRoute: true),
            Outing(sport: .running, name: "Lunch run", start: at(-4, 12, 10), end: at(-4, 12, 46), miles: 3.6,
                   climb: 110, heart: 149, highest: 171, calories: 372, steps: 5940),
            Outing(sport: .training, name: "Strength", start: at(-6, 17, 35), end: at(-6, 18, 15), miles: nil,
                   climb: nil, heart: 109, highest: 141, calories: 236, steps: 620),
            Outing(sport: .hiking, name: "Dove Creek loop", start: at(-9, 9, 40), end: at(-9, 12, 25), miles: 4.9,
                   climb: 980, heart: 116, highest: 149, calories: 910, steps: 10700, hasRoute: true),
            Outing(sport: .running, name: "River run", start: at(-12, 17, 5), end: at(-12, 17, 46), miles: 4.1,
                   climb: 130, heart: 146, highest: 168, calories: 421, steps: 6700),
            Outing(sport: .hiking, name: "Newton Bald", start: at(-16, 8, 30), end: at(-16, 14, 10), miles: 10.7,
                   climb: 2910, heart: 124, highest: 165, calories: 1950, steps: 23600, hasRoute: true),
        ]
        var random = Random(seed: 7)
        nights = Self.nights(&random)
        hike = Route(miles: 11.1, climb: 2620, seed: 3)
        live(&random)
    }

    // MARK: Nights

    private static func nights(_ random: inout Random) -> [Rest] {
        // From the evening before to the morning of these days, the newest first; older weeks repeat them loosely.
        let week: [(from: Double, to: Double, score: Int, hrv: Int, breathing: Double, oxygen: Int)] = [
            (22 * 60 + 12, 6 * 60 + 18, 86, 64, 13.6, 95), (22 * 60 + 20, 6 * 60 + 40, 84, 62, 13.7, 95),
            (23 * 60 + 55, 7 * 60 + 20, 61, 49, 14.8, 93), (22 * 60 + 40, 6 * 60 + 5, 83, 63, 13.5, 96),
            (22 * 60 + 58, 6 * 60 + 31, 81, 61, 13.7, 95), (23 * 60 + 5, 6 * 60 + 25, 76, 55, 14.1, 94),
            (22 * 60 + 50, 6 * 60 + 20, 79, 58, 13.9, 95),
        ]
        return (0..<days - 1).map { back in
            let model = week[back % 7], old = back >= 7
            let shift = old ? (random.next() - 0.5) * 40 : 0
            var night = Rest(
                start: Double(-back - 1) * 1440 + model.from + shift.rounded(),
                end: Double(-back) * 1440 + model.to + (old ? ((random.next() - 0.5) * 30).rounded() : 0),
                score: model.score + (old ? Int((random.next() - 0.5) * 8) : 0), day: -back,
                variability: model.hrv + (old ? Int((random.next() - 0.5) * 8) : 0),
                breathing: model.breathing + (old ? (random.next() - 0.5) * 0.8 : 0), oxygen: model.oxygen)
            night.stages = stages(of: night, &random)
            return night
        }
    }

    static func stages(of night: Rest, _ random: inout Random) -> [(level: SleepLevel, start: Double, end: Double)] {
        var result: [(level: SleepLevel, start: Double, end: Double)] = []
        var t = night.start, cycle = 0.0
        let isPoor = night.score < 70
        func add(_ level: SleepLevel, _ minutes: Double) {
            let length = min(minutes.rounded(), night.end - t)
            guard length > 0 else { return }
            result.append((level, t, t + length))
            t += length
        }
        add(.light, 16 + random.next() * 6)
        while t < night.end - 24 {
            let deep = (isPoor ? 14 : 34) - cycle * (isPoor ? 4 : 8) + random.next() * 7
            if deep > 6 { add(.deep, deep) }
            add(.light, 24 + random.next() * 14 + cycle * 3)
            add(.rem, 9 + cycle * 6 + random.next() * 6)
            let wakes = night.score == 86 ? [0, 1, 3].contains(cycle) : random.next() < (isPoor ? 0.95 : 0.4)
            if wakes { add(.awake, (isPoor ? 9 : 4) + random.next() * 4) }
            add(.light, 8 + random.next() * 9)
            cycle += 1
        }
        add(.light, 999)
        return result
    }

    // MARK: Days

    /// The body, five minutes at a time.
    private mutating func live(_ random: inout Random) {
        var rate = 54.0, charge = 62.0, noise = 0.0, walked = 0.0, climbed = 0.0, burned = 0.0
        for i in 0..<Self.days * 288 {
            let t = Double(first + i * 5), day = (t / 1440).rounded(.down), m = t - day * 1440, h = m / 60
            if m == 0 { walked = 0; climbed = 0; burned = 0 }
            noise = noise * 0.7 + (random.next() - 0.5) * 9
            let weekday = (Int(day) % 7 + 7) % 7
            let works = (1...3).contains(weekday) && h > 8.6 && h < 17
            let night = nights.first { t >= $0.start && t < $0.end }
            let outing = outings.first { t >= $0.start && t < $0.end }
            let want: Double, tense: Double, drain: Double, pace: Double
            if let night {
                let level = night.stages.first { t < $0.end }?.level ?? .light
                let poor = night.score < 70
                let base: (heart: Double, stress: Double) = switch level {
                case .awake, .unmeasurable: (62, 30)
                case .light: (53, 15)
                case .rem: (56, 19)
                case .deep: (48, 8)
                }
                want = base.heart + (poor ? 6 : 0) + noise * 0.28
                tense = base.stress + (poor ? 14 : 0) + noise * 0.6
                let gain: Double = level == .deep ? 1.25 : level == .awake ? 0 : 0.95
                drain = -(poor ? 0.42 : 0.74) * gain
                pace = 0.3
            } else if let outing {
                want = heart(of: outing, at: t) + noise * 0.6
                tense = 26
                let stops = outing.miles == 11.1 ? Self.stops : []
                let walking = outing.length - stops.reduce(0) { $0 + $1.1 }
                let isStill = stops.contains { t >= $0.0 && t < $0.0 + $0.1 }
                walked += isStill ? 14 : outing.steps / (walking / 5) * (0.88 + random.next() * 0.3)
                climbed += Double(outing.climb ?? 0) / 10.8 / (outing.length / 5)
                burned += Double(outing.calories) / (outing.length / 5)
                drain = 0.18 + max(0, want - 80) * 0.0142
                pace = 0.62
            } else {
                let isMorning = h > 6.6 && h < 8.6, isLate = h > 20.5 || h < 5
                let after = outings.first { t >= $0.end && t < $0.end + 150 }
                let glow: Double = after.map { 15 * exp(-(t - $0.end) / 55) } ?? 0
                let task: Double = works ? 21 * (0.6 + 0.4 * sin(t / 47)) : 0
                want = 66.0 + (works ? 7.0 : 0) + (isMorning ? 9.0 : 0) - (isLate ? 7.0 : 0) + glow + noise
                tense = 28.0 + task - (isLate ? 9.0 : 0) + noise * 1.8 + (after == nil ? 0 : 8.0)
                let busy = max(0, sin(t / 61) + 0.25 * sin(t / 17))
                let step = (isLate ? 14 : 86) * busy * (0.5 + random.next()) + (isMorning ? 40 : 0)
                walked += step
                burned += step * 0.036
                climbed += random.next() < 0.02 ? 1 : 0
                drain = (0.235 + (works ? 0.07 : 0) + max(0, tense - 35) * 0.004) * (after == nil ? 1 : 0.75)
                pace = 0.45
            }
            rate += (want - rate) * pace
            charge = max(6, min(97, charge - drain))
            heart.append(rate)
            energy.append(charge)
            stress.append(max(4, min(88, tense)))
            steps.append(walked)
            floors.append(climbed)
            calories.append(burned)
        }
    }

    // MARK: Activities

    /// Three proper stops on the hike: a drink, lunch at the shelter, and boots off at the creek.
    static let stops = [(at(0, 9, 58), 10.0), (at(0, 11, 28), 32.0), (at(0, 13, 12), 12.0)]

    /// How much of the way is behind, 0 to 1.
    func share(of outing: Outing, at t: Double) -> Double {
        var still = 0.0, all = 0.0
        if outing.miles == 11.1 {
            for (start, length) in Self.stops { all += length; still += max(0, min(length, t - start)) }
        }
        return max(0, min(1, (t - outing.start - still) / (outing.length - all)))
    }

    func heart(of outing: Outing, at t: Double) -> Double {
        if outing.miles == 11.1, Self.stops.contains(where: { t >= $0.0 && t < $0.0 + $0.1 }) { return 88 }
        let m = t - outing.start
        let start = -22 * exp(-m / 3)
        if outing.hasRoute {
            let share = share(of: outing, at: t), swing = 5 * sin(t / 23) + 3 * sin(t / 7)
            let climb = share < 0.45 ? sin(share / 0.45 * .pi) * 30 + 6 : -10 + 8 * sin(share * 40)
            return min(Double(outing.heart) + climb + swing + start, Double(outing.highest))
        }
        let sway = outing.sport == .training ? 13 * max(-0.7, sin(m * 1.25)) : 5 * sin(m * 0.9) * sin(m * 0.31)
        return min(Double(outing.heart) + 9 * min(m / outing.length, 1) - 2 + sway + start, Double(outing.highest))
    }

    func recording(of index: Int) -> Activity {
        let outing = outings[index]
        let route = outing.hasRoute ? (index == 0 ? hike : Route(miles: outing.miles!, climb: outing.climb!, seed: index + 3)) : nil
        var activity = Activity()
        activity.track.reserveCapacity(Int(outing.length * 6) + 1)
        for tick in 0...Int(outing.length * 6) {
            let t = outing.start + Double(tick) / 6
            let share = share(of: outing, at: t)
            var point = TrackPoint(time: date(t), heartRate: Int(heart(of: outing, at: t).rounded()))
            // Once off the planned way of the long hike, to a place to look from: some 200 m of it away from the line.
            let aside = index == 0 ? route?.aside(at: share, from: 0.63, length: 420, metres: -170) : nil
            if let miles = outing.miles { point.distance = share * miles * 1609.344 }
            if outing.sport != .training, t > outing.start {
                point.cadence = Int((outing.sport == .running ? 84 : 56) + 3 * sin(t / 5))
            }
            point.temperature = Int((14 + 7 * share + sin(t / 31)).rounded())
            if let place = aside ?? route?.place(at: share) {
                (point.latitude, point.longitude, point.altitude) = (place.latitude, place.longitude, place.elevation)
            }
            activity.track.append(point)
        }
        // The lunch run has four laps the runner pressed.
        if outing.miles == 3.6 {
            let pressed: [(from: Double, minutes: Double, miles: Double)] =
                [(0, 9.5, 1.3), (9.5, 8, 0.9), (17.5, 10.5, 1), (28, 8, 0.4)]
            for lap in pressed {
                let heart: Int = outing.heart + Int(lap.miles * 6) - 5
                activity.laps.append(Lap(
                    start: date(outing.start + lap.from), timerTime: lap.minutes * 60, distance: lap.miles * 1609.344,
                    averageHeartRate: heart, ascent: Int(lap.miles * 9)))
            }
        }
        activity.sessions = [ActivitySession(
            sport: outing.sport, name: outing.name, start: date(outing.start), elapsedTime: outing.length * 60,
            timerTime: outing.length * 60,
            movingTime: outing.miles == 11.1 ? (outing.length - Self.stops.reduce(0) { $0 + $1.1 }) * 60 : nil,
            distance: outing.miles.map { $0 * 1609.344 },
            ascent: outing.climb.map { Int(Double($0) * 0.3048) }, calories: outing.calories,
            averageHeartRate: outing.heart, maximumHeartRate: outing.highest,
            minimumTemperature: 14, maximumTemperature: 22, aerobicTrainingEffect: 3.2, anaerobicTrainingEffect: 0.6,
            trainingLoad: 128, bodyBatteryStart: 82, bodyBatteryEnd: 41,
            heartRateZones: HeartRateZones(upperLimits: [92, 112, 128, 148, 167, 185], times: []))]
        return activity
    }
}

/// A made-up loop in the hills.
struct Route: Sendable {
    private var places: [(latitude: Double, longitude: Double, elevation: Double)] = []

    /// Without `around` it lies in the hills of the four weeks, a seed further on a bit further away.
    init(miles: Double, climb: Int, seed: Int, around: (latitude: Double, longitude: Double)? = nil, steps: Int = 1200) {
        let s = Double(seed)
        // A long loop that wanders; its size follows from the length it must have.
        func shape(_ share: Double) -> (x: Double, y: Double) {
            let a = share * 2 * .pi
            let wander = 1 + 0.09 * sin(5 * a + s) + 0.05 * sin(11 * a + 2 * s) + 0.03 * sin(23 * a)
            return (0.42 * (sin(a) + 0.18 * sin(3 * a + s)) * wander, (1 - cos(a) - 0.1 * sin(2 * a)) * wander)
        }
        let count = steps
        var length = 0.0
        for i in 1...count {
            let a = shape(Double(i - 1) / Double(count)), b = shape(Double(i) / Double(count))
            length += hypot(b.x - a.x, b.y - a.y)
        }
        let scale = miles * 1609.344 / length
        let start = around ?? (latitude: 38.52 + s * 0.012, longitude: -78.37 + s * 0.02), lean = s * 0.5 - 1.6
        let narrow = cos((around?.latitude ?? 38.52) * .pi / 180)
        for i in 0...count {
            let share = Double(i) / Double(count), p = shape(share)
            let x = (p.x * cos(lean) - p.y * sin(lean)) * scale, y = (p.x * sin(lean) + p.y * cos(lean)) * scale
            let rise = pow(sin(share * .pi), 1.4) * 0.86 + 0.09 * sin(share * 6 * .pi) * sin(share * .pi)
            places.append((start.latitude + y / 111_200, start.longitude + x / (111_200 * narrow),
                           520 + rise * Double(climb) * 0.3048))
        }
    }

    /// The points of the loop.
    var points: [(latitude: Double, longitude: Double, elevation: Double)] { places }

    /// A bulge to one side of the line: `length` metres of it from `from` on, `metres` away at its middle. Nil outside.
    func aside(at share: Double, from: Double, length: Double, metres: Double)
        -> (latitude: Double, longitude: Double, elevation: Double)? {
        let narrow = cos(places[0].latitude * .pi / 180)
        func flat(_ a: (latitude: Double, longitude: Double, elevation: Double),
                  _ b: (latitude: Double, longitude: Double, elevation: Double)) -> (x: Double, y: Double) {
            ((b.longitude - a.longitude) * 111_200 * narrow, (b.latitude - a.latitude) * 111_200)
        }
        let whole = zip(places, places.dropFirst()).reduce(0) { sum, pair in
            let step = flat(pair.0, pair.1)
            return sum + hypot(step.x, step.y)
        }
        let along = (share - from) * whole / length
        guard along > 0, along < 1 else { return nil }
        let across = flat(place(at: from), place(at: from + length / whole))
        let size = max(hypot(across.x, across.y), 1), out = pow(sin(along * .pi), 2) * metres
        var here = place(at: share)
        here.longitude += across.y / size * out / (111_200 * narrow)
        here.latitude -= across.x / size * out / 111_200
        return here
    }

    func place(at share: Double) -> (latitude: Double, longitude: Double, elevation: Double) {
        let at = share * Double(places.count - 1), i = min(Int(at), places.count - 2), rest = at - Double(i)
        let a = places[i], b = places[i + 1]
        return (a.latitude + (b.latitude - a.latitude) * rest, a.longitude + (b.longitude - a.longitude) * rest,
                a.elevation + (b.elevation - a.elevation) * rest)
    }
}

/// The same numbers every time.
struct Random {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    /// 0 up to 1.
    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
}
