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
    /// The one thing that matters most now, for a line on the watch, which has room for eleven letters: "Rain 2 PM", "Dry
    /// 10 AM", "Sleep -1:15", "Ready 3 PM". Nil when there is nothing to say.
    public var line: String?

    public init(_ facts: Facts, now: Double, words: Words) {
        let midnight = Double(Clock.day(of: now)) * 1440
        let woke = facts.woke.flatMap { $0 > midnight - 360 ? $0 : nil }
        // Whoever sleeps long has a morning, too.
        let isMorning = now >= woke ?? midnight + 300 && now < max(midnight + 720, (woke ?? midnight) + 180)
        let body = isMorning ? Self.body(facts) : [], sky = Sky(facts.hours, now: now)
        let isUsual = isMorning && body.isEmpty && facts.asleep != nil && facts.usualSleep != nil
            && facts.vitals.contains { $0.usual != nil }
        let recovered = facts.recovered.flatMap { $0 - now >= 60 ? $0 : nil }

        if isMorning {
            var parts: [String] = isUsual ? ["all as usual"] : body.map(\.text)
            if let recovered { parts.append("recovering until \(Self.time(recovered, now: now, words))") }
            if let spell = sky.spell { parts.append(spell.text(now, words)) } else if let range = sky.range(words) {
                parts.append("dry, \(range)")
            }
            sentence = parts.isEmpty ? nil : Self.capital(parts.joined(separator: ", "))
        }

        // The nearest and the roughest first.
        var lines: [String?] = []
        var event: String?
        if let next = facts.event, next.minute >= now, next.minute < midnight + 1440 {
            event = "\(words.clock(next.minute).time) \(next.name)"
            if next.minute - now <= 60 { lines.append(event) }
        }
        let spell = sky.spell?.short(now, words)
        if let near = sky.spell, near.sky.rawValue > Hour.Sky.rain.rawValue, near.start - now < 180 { lines.append(spell) }
        let ready = isMorning ? recovered.map { "ready \(Self.time($0, now: now, words, isShort: true))" } : nil
        lines += [body.first?.short, spell, ready, event, sky.range(words)]
        line = lines.compactMap(\.self).first.map(Self.capital)
    }

    // MARK: Night and body

    /// What is far enough from the person's usual to be worth a word, the night first.
    private static func body(_ facts: Facts) -> [(text: String, short: String)] {
        var result: [(text: String, short: String)] = []
        if let asleep = facts.asleep, let usual = facts.usualSleep {
            let quarters = ((asleep - usual) / 15).rounded()
            if abs(quarters) >= 3 {
                let minutes = Int(abs(quarters)) * 15, than = quarters < 0 ? "less" : "more"
                let sign = quarters < 0 ? "-" : "+"
                let short = "sleep \(sign)\(minutes / 60):\(minutes % 60 < 10 ? "0" : "")\(minutes % 60)"
                result.append(("\(length(minutes)) \(than) sleep than usual", short))
            }
        }
        for vital in facts.vitals {
            guard let usual = vital.usual else { continue }
            // One day in ten lies beyond an end of the usual by chance: only what is well beyond it, and only where
            // that is no good sign.
            let well = (usual.upperBound - usual.lowerBound) * 0.15
            let isLow = vital.value < usual.lowerBound - well, isHigh = vital.value > usual.upperBound + well
            switch vital.kind {
            case .restingHeart where isHigh: result.append(("resting heart rate high", "pulse high"))
            case .variability where isLow: result.append(("HRV low", "HRV low"))
            case .breathing where isHigh: result.append(("breathing fast", "breath fast"))
            case .oxygen where isLow: result.append(("blood oxygen low", "oxygen low"))
            default: break
            }
        }
        return result
    }

    /// "45 min", "1 h", "1 h 15 min".
    private static func length(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        return [hours > 0 ? "\(hours) h" : nil, rest > 0 ? "\(rest) min" : nil].compactMap(\.self).joined(separator: " ")
    }

    /// "3 PM", "tomorrow", "Sunday"; short "Sun".
    private static func time(_ minute: Double, now: Double, _ words: Words, isShort: Bool = false) -> String {
        // The hour in which it is over has to have passed.
        let end = (minute / 60).rounded(.up) * 60, days = Clock.day(of: end) - Clock.day(of: now)
        switch days {
        case 0: return words.hour(Int(Clock.ofDay(end) / 60))
        case 1 where !isShort: return "tomorrow"
        default: return isShort ? words.shortWeekday(Clock.day(of: end)) : words.weekday(Clock.day(of: end))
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
                let name = sky == .ice ? "freezing rain" : sky == .storm ? "thunderstorm" : "\(sky)"
                return when(now, words, from: "\(name) from", until: "\(name) until", always: "\(name) all day")
            }

            func short(_ now: Double, _ words: Words) -> String {
                when(now, words, from: "\(sky)", until: "dry", always: "\(sky) all day")
            }

            private func when(_ now: Double, _ words: Words, from: String, until: String, always: String) -> String {
                guard start <= now else { return "\(from) \(words.hour(Int(Clock.ofDay(start) / 60)))" }
                guard let end, end - now < 480 else { return always }
                return "\(until) \(words.hour(Int(Clock.ofDay(end) / 60)))"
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
