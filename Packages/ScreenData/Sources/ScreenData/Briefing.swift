import Foundation

/// What is worth knowing now, in few words: what of the night and the body is not as usual, what the sky brings, what
/// comes next. It says only what was measured, forecast or written down, and gives no advice.
public struct Briefing: Equatable, Sendable {
    /// One hour of the forecast.
    public struct Hour: Equatable, Sendable {
        /// The worse the later.
        public enum Sky: Int, Sendable { case dry, rain, snow, ice, storm }

        /// On the watch's clock.
        public var start: Double
        public var sky: Sky
        public var celsius: Double

        public init(start: Double, sky: Sky, celsius: Double) { (self.start, self.sky, self.celsius) = (start, sky, celsius) }
    }

    public struct Facts: Equatable, Sendable {
        /// When the night ended, how long it was slept, and how long usually.
        public var woke: Double?
        public var asleep: Double?
        public var usualSleep: Double?
        public var vitals: [Vital] = []
        /// When the body has recovered from its last effort.
        public var recovered: Double?
        /// In order.
        public var hours: [Hour] = []
        /// The next entry in the calendar.
        public var event: (minute: Double, name: String)?

        public init() {}

        public static func == (a: Facts, b: Facts) -> Bool {
            a.woke == b.woke && a.asleep == b.asleep && a.usualSleep == b.usualSleep && a.vitals == b.vitals
                && a.recovered == b.recovered && a.hours == b.hours && a.event?.minute == b.event?.minute
                && a.event?.name == b.event?.name
        }
    }

    /// For the iPhone, from waking until noon. Nil at other times, and when nothing is known.
    public var sentence: String?
    /// The one thing that matters most now, for a line on the watch. Nil when there is nothing to say.
    public var line: String?

    public init(_ facts: Facts, now: Double, words: Words) {
        let midnight = Double(Clock.day(of: now)) * 1440
        let woke = facts.woke.flatMap { $0 > midnight - 360 ? $0 : nil }
        // Whoever sleeps long has a morning, too.
        let isMorning = now >= woke ?? midnight + 300 && now < max(midnight + 720, (woke ?? midnight) + 180)
        let body = isMorning ? Self.body(facts) : [], sky = Sky(facts.hours, now: now)
        let isUsual = isMorning && body.isEmpty && facts.asleep != nil && facts.usualSleep != nil
            && facts.vitals.contains { $0.usual != nil }
        let recovering = facts.recovered.flatMap { $0 - now >= 60 ? "recovering until \(Self.time($0, now: now, words))" : nil }

        if isMorning {
            var parts: [String] = isUsual ? ["all as usual"] : body.map(\.text)
            if let recovering { parts.append(recovering) }
            if let text = sky.text(now, words) { parts.append(text) }
            sentence = parts.isEmpty ? nil : Self.capital(parts.joined(separator: ", "))
        }

        // The nearest and the roughest first.
        var lines: [String?] = []
        var event: String?
        if let next = facts.event, next.minute >= now, next.minute < midnight + 1440 {
            event = "\(words.time(next.minute)) \(next.name)"
            if next.minute - now <= 60 { lines.append(event) }
        }
        let spell = sky.spell?.text(now, words)
        if let near = sky.spell, near.sky.rawValue > Hour.Sky.rain.rawValue, near.start - now < 180 { lines.append(spell) }
        lines += [body.first?.short, spell, isMorning ? recovering : nil, event, sky.range(words)]
        line = lines.compactMap(\.self).first.map(Self.capital)
    }

    // MARK: Night and body

    /// What is far enough from the person's usual to be worth a word, the night first.
    private static func body(_ facts: Facts) -> [(text: String, short: String)] {
        var result: [(text: String, short: String)] = []
        if let asleep = facts.asleep, let usual = facts.usualSleep {
            let quarters = ((asleep - usual) / 15).rounded()
            if abs(quarters) >= 3 {
                let much = "\(length(abs(quarters) * 15)) \(quarters < 0 ? "less" : "more") sleep"
                result.append(("\(much) than usual", much))
            }
        }
        for vital in facts.vitals {
            guard let usual = vital.usual else { continue }
            // One day in ten lies beyond an end of the usual by chance: only what is well beyond it, and only where
            // that is no good sign.
            let well = (usual.upperBound - usual.lowerBound) * 0.15
            let isLow = vital.value < usual.lowerBound - well, isHigh = vital.value > usual.upperBound + well
            switch vital.kind {
            case .restingHeart where isHigh: result.append(("resting heart rate high", "resting pulse high"))
            case .variability where isLow: result.append(("HRV low", "HRV low"))
            case .breathing where isHigh: result.append(("breathing fast", "breathing fast"))
            case .oxygen where isLow: result.append(("blood oxygen low", "blood oxygen low"))
            default: break
            }
        }
        return result
    }

    /// "45 min", "1 h", "1 h 15 min".
    private static func length(_ minutes: Double) -> String {
        let hours = Int(minutes) / 60, rest = Int(minutes) % 60
        return [hours > 0 ? "\(hours) h" : nil, rest > 0 ? "\(rest) min" : nil].compactMap(\.self).joined(separator: " ")
    }

    /// "3 PM", "tomorrow", "Sunday".
    private static func time(_ minute: Double, now: Double, _ words: Words) -> String {
        // The hour in which it is over has to have passed.
        let end = (minute / 60).rounded(.up) * 60, days = Clock.day(of: end) - Clock.day(of: now)
        switch days {
        case 0: return words.hour(Int(Clock.ofDay(end) / 60))
        case 1: return "tomorrow"
        default: return words.weekday(Clock.day(of: end))
        }
    }

    private static func capital(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    // MARK: The sky

    /// What the next hours bring.
    private struct Sky {
        struct Spell {
            var sky: Hour.Sky
            var start: Double
            /// Nil when it lasts for as long as is known.
            var end: Double?

            func text(_ now: Double, _ words: Words) -> String {
                let name = switch sky {
                case .dry: "dry"
                case .rain: "rain"
                case .snow: "snow"
                case .ice: "freezing rain"
                case .storm: "thunderstorm"
                }
                guard start <= now else { return "\(name) from \(words.hour(Int(Clock.ofDay(start) / 60)))" }
                guard let end, end - now < 480 else { return "\(name) all day" }
                return "\(name) until \(words.hour(Int(Clock.ofDay(end) / 60)))"
            }
        }

        var spell: Spell?
        /// From now to midnight.
        var celsius: ClosedRange<Double>?

        init(_ hours: [Hour], now: Double) {
            let ahead = hours.filter { $0.start + 60 > now }
            let midnight = Double(Clock.day(of: now) + 1) * 1440
            let today = ahead.filter { $0.start < midnight }.map(\.celsius)
            if today.count >= 3, let low = today.min(), let high = today.max() { celsius = low...high }

            // What begins late at night is nobody's business before.
            let latest = min(max(midnight - 60, now + 180), now + 720)
            guard let first = ahead.firstIndex(where: { $0.sky != .dry }), ahead[first].start < latest else { return }
            var last = first
            // One dry hour in between is no end.
            for i in ahead.indices[(first + 1)...] where ahead[i].sky != .dry {
                guard i - last <= 2 else { break }
                last = i
            }
            let worst = ahead[first...last].max { $0.sky.rawValue < $1.sky.rawValue }!.sky
            spell = Spell(sky: worst, start: ahead[first].start, end: last + 1 < ahead.count ? ahead[last].start + 60 : nil)
        }

        func text(_ now: Double, _ words: Words) -> String? { spell?.text(now, words) ?? range(words).map { "dry, \($0)" } }
        func range(_ words: Words) -> String? { celsius.map(words.temperatures) }
    }
}

extension Pages {
    static let usualNights = 7

    /// What the store knows for a briefing at `now`; the sky and the calendar come from elsewhere.
    public func briefing(now: Double) throws -> Briefing.Facts {
        var facts = Briefing.Facts()
        let today = Clock.day(of: now), history = try sleepHistory()
        if let day = history.days[today], let night = day.night {
            (facts.woke, facts.asleep) = (Double(today) * 1440 + night.upperBound, day.asleep)
            let before = (today - Self.usualDays..<today).compactMap { history.days[$0]?.asleep }.filter { $0 > 0 }.sorted()
            if before.count >= Self.usualNights { facts.usualSleep = before[before.count / 2] }
            facts.vitals = try vitals(on: today)
        }
        facts.recovered = try training(now: now)?.recovery?.end
        return facts
    }
}
