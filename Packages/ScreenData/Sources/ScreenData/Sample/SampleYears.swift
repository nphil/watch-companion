import Foundation
import WatchData

/// Three years before the four weeks, for the made-up watch `years`: seasons, a training block, a week of being ill,
/// holidays, weeks the watch lay in a drawer, and the activities of all that. Old days are thin (some readings and
/// the totals), so that all of it is made in a moment. Times are minutes from the same midnight as `SampleWorld`.
struct SampleYears: Sendable {
    /// Days before the last one: the first old day, and the last one before the four weeks begin.
    static let first = -(SampleWorld.days - 1) - 1095, last = -SampleWorld.days
    /// Three hills where one may well go: at home and on two holidays.
    static let home = (latitude: 38.57, longitude: -78.29), west = (latitude: 37.75, longitude: -119.59),
        north = (latitude: 44.34, longitude: -68.27)

    struct Day: Sendable {
        var day: Int
        var isWorn: Bool
        var resting: Int, variability: Int, stress: Double
        var steps: Int, floors: Int, calories: Int, moderate: Int, vigorous: Int
        /// Charge after the night.
        var morning: Double
    }

    struct Outing: Sendable {
        var sport: Sport, name: String?
        /// Minutes.
        var start: Double, length: Double
        /// Miles, feet.
        var miles: Double?, climb: Int?
        var heart: Int, highest: Int, calories: Int
        /// Where the loop begins; nil for what stays indoors.
        var place: Place?
    }

    struct Week: Sendable {
        var day: Int, load: Int, low: Int, high: Int
    }

    private(set) var days: [Day] = []
    private(set) var nights: [SampleWorld.Rest] = []
    private(set) var outings: [Outing] = []
    private(set) var weeks: [Week] = []
    /// Oldest first; the four weeks' own begin where these end.
    private(set) var vo2Max: [(day: Int, value: Double)] = []

    /// `day`: days since 1970 of the last day.
    init(day: Int) {
        var random = Random(seed: 11)
        var load = 0.0
        for d in Self.first...Self.last + 1 {
            let mood = Mood(d, absolute: day + d)
            var worn = !mood.isInDrawer && random.next() > 0.012
            if d == Self.last + 1 { worn = true }
            func noise(_ size: Double) -> Double { (random.next() - 0.5) * 2 * size }
            // The body over three years: slowly fitter.
            let resting = 56 - 6.5 * mood.progress + 1.2 * mood.winter - 2.2 * mood.training + 9 * mood.ill
                - 1.2 * mood.holiday + noise(1.6)
            let variability = 49 + 11 * mood.progress - 2 * mood.winter + 4 * mood.training - 18 * mood.ill
                + 5 * mood.holiday + noise(7)
            let stress = 34 - 4 * mood.progress + 2 * mood.winter + 15 * mood.ill - 8 * mood.holiday
                + (mood.isWeekend ? -3 : 3) + noise(6)
            let outing = worn ? Self.outing(on: d, mood, &random) : nil
            if let outing, d <= Self.last { outings.append(outing) }
            let walked = 7600 - 1500 * mood.winter + 5200 * mood.holiday - 5200 * mood.ill + 1600 * mood.training
                + noise(2400)
            let climbed = Double(outing?.climb ?? 0) / 10 + 8 + noise(5)
            let steps = Int(max(900, walked)) + (outing?.sport == .cycling ? 0 : Int((outing?.miles ?? 0) * 2100))
            // The night that ended on this day.
            let early = mood.isWeekend ? 25.0 : 0
            let length = 455 + 14 * mood.winter + 25 * mood.holiday + 55 * mood.ill + early + noise(42)
            let from = Double((d - 1) * 1440) + 22.6 * 60 + noise(45) + early
            let score = min(95, Int(77 + 6 * mood.holiday - 19 * mood.ill + (length - 455) / 9 + noise(8)))
            var night = SampleWorld.Rest(
                start: from.rounded(), end: (from + length).rounded(), score: score, day: d,
                variability: Int(variability.rounded()), breathing: 13.7 + 1.7 * mood.ill + noise(0.35),
                oxygen: Int((95 - 2 * mood.ill + noise(1)).rounded()))
            if worn, random.next() > 0.03 {
                night.stages = SampleWorld.stages(of: night, &random)
                nights.append(night)
            }
            if d <= Self.last {
                days.append(Day(
                    day: d, isWorn: worn, resting: Int(resting.rounded()), variability: Int(variability.rounded()),
                    stress: stress, steps: steps, floors: Int(max(1, climbed)),
                    calories: Int(Double(steps) * 0.036) + (outing?.calories ?? 0),
                    moderate: Int(max(0, 18 + 12 * mood.holiday + noise(14))),
                    vigorous: Int((outing?.length ?? 0) * 0.3),
                    morning: min(96, max(35, 80 + Double(score - 77) * 0.9 + noise(6)))))
            }
            // A week's load, Monday to Sunday, the watch's band around what was usual lately.
            load += outing.map { $0.length * Double($0.heart - 90) / 24 } ?? 0
            if (day + d + 3) % 7 == 6 {
                // The last eight weeks have the loads of the four weeks' training.
                if d < -63, worn {
                    let usual = 240 + 110 * mood.progress + 130 * mood.training
                    weeks.append(Week(day: d, load: Int(load * 0.6 + usual * 0.5 + noise(30)),
                                      low: Int(usual * 0.8), high: Int(usual * 1.4)))
                }
                load = 0
            }
            if d % 12 == 0, d < -344, worn {
                let since = Double(d - Self.first) / Double(-344 - Self.first)
                vo2Max.append((d, (40 + 5 * since + 1.2 * mood.training - 1.5 * mood.ill + noise(0.6)).rounded()))
            }
        }
    }

    /// What the calendar brought on one day; shares are 0 to 1.
    private struct Mood {
        var progress: Double
        var winter: Double, training: Double, ill: Double, holiday: Double
        var isWeekend: Bool, isInDrawer: Bool, goesWest: Bool

        init(_ day: Int, absolute: Int) {
            progress = Double(day - SampleYears.first) / Double(SampleYears.last - SampleYears.first)
            // 10957 is January 1, 2000.
            let years = Double(absolute - 10957) / 365.2425, phase = years - years.rounded(.down)
            winter = cos(phase * 2 * .pi)
            // Twelve weeks that build up and end with a rest.
            training = (-212 ..< -128).contains(day) ? min(1, Double(day + 212) / 56) : 0
            ill = (-431 ..< -423).contains(day) ? sin(Double(day + 432) / 9 * .pi) : 0
            holiday = (0.515..<0.553).contains(phase) || (0.775..<0.795).contains(phase) ? 1 : 0
            goesWest = Int(years.rounded(.down)) % 2 == 0
            let weekday = (absolute + 3) % 7
            isWeekend = weekday >= 5
            isInDrawer = (-655 ..< -642).contains(day) || (-892 ..< -888).contains(day) || (-318 ..< -315).contains(day)
        }
    }

    private static let hikes = ["Old Rag", "Stony Man", "Hawksbill", "Little Devils Stairs", "Bearfence", "White Oak Canyon"]
    private static let westHikes = ["Mist Trail", "Four Mile Trail", "North Dome", "Sentinel Dome"]
    private static let northHikes = ["Beehive", "Precipice", "Cadillac Ridge", "Jordan Pond"]

    private static func outing(on day: Int, _ mood: Mood, _ random: inout Random) -> Outing? {
        guard mood.ill == 0 else { return nil }
        let keen = 1 + 0.6 * mood.training
        let chance = random.next() / keen, sport: Sport
        if mood.holiday > 0 {
            guard chance < 0.45 else { return nil }
            sport = .hiking
        } else {
            let hike = mood.isWeekend ? 0.23 : 0.01, run = mood.isWeekend ? 0.04 : 0.07
            let ride = (mood.winter < 0 ? 0.04 : 0.01), walk = 0.03, strength = 0.035
            switch chance {
            case ..<hike: sport = .hiking
            case ..<(hike + run): sport = .running
            case ..<(hike + run + ride): sport = .cycling
            case ..<(hike + run + ride + walk): sport = .walking
            case ..<(hike + run + ride + walk + strength): sport = .training
            default: return nil
            }
        }
        let size = random.next(), hour = mood.isWeekend || mood.holiday > 0 ? 8 + random.next() * 3 : 17 + random.next() * 2
        let miles: Double?, climb: Int?, pace: Double, heart: Int
        var name: String?
        switch sport {
        case .hiking:
            let length = 3.5 + size * 8
            (miles, climb, pace, heart) = (length, Int(length * (170 + random.next() * 120)), 27, 116)
        case .running: (miles, climb, pace, heart) = (2.8 + size * 5.5, Int(50 + size * 260), 10.2 - 0.8 * mood.progress, 148)
        case .cycling: (miles, climb, pace, heart) = (11 + size * 22, Int(300 + size * 1500), 4.6, 132)
        case .walking: (miles, climb, pace, heart) = (1.2 + size * 2.2, Int(20 + size * 110), 19, 97)
        default: (miles, climb, pace, heart) = (nil, nil, 0, 108)
        }
        let length = miles.map { $0 * pace + Double(climb ?? 0) / 60 } ?? 32 + size * 25
        let spot = mood.holiday > 0 ? (mood.goesWest ? west : north) : home
        let beat = heart + Int((random.next() - 0.5) * 12)
        if sport == .hiking, random.next() < 0.6 {
            let names = mood.holiday > 0 ? (mood.goesWest ? westHikes : northHikes) : hikes
            name = names[Int(random.next() * Double(names.count))]
        } else if random.next() < 0.08 {
            name = sport == .running ? "Lunch run" : sport == .cycling ? "Valley loop" : sport == .walking ? "Evening walk" : "Strength"
        }
        let place = miles.map { _ in
            Place(latitude: spot.latitude + (random.next() - 0.5) * 0.09, longitude: spot.longitude + (random.next() - 0.5) * 0.11)
        }
        return Outing(sport: sport, name: name, start: Double(day * 1440) + (hour * 60).rounded(), length: length.rounded(),
                      miles: miles, climb: climb, heart: beat, highest: beat + 22 + Int(random.next() * 14),
                      calories: Int(length * Double(beat - 55) / 9), place: place)
    }
}
