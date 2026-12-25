import Foundation
import WatchData
import WatchLink

extension Workout {
    /// Reads a workout from somebody's own words: "10 min warm up, 5 x 3 min hard with 2 min easy, cool down 10 min". By
    /// rules, not by a language model: what cannot be read whole, down to the last number, is nil and nothing is guessed.
    public init?(_ text: String) {
        let words = WorkoutWish.plain(text)
        let sport = WorkoutWish.sport(in: words)
        guard let parts = WorkoutWish.parts(in: words), !parts.isEmpty else { return nil }
        self.init(name: "", sport: sport, parts: parts)
        guard stepCount <= Self.mostSteps else { return nil }
        name = WorkoutWish.name(parts, sport)
    }
}

enum WorkoutWish {
    private typealias Step = Workout.Step

    // MARK: The words

    private static let numbers = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven",
                                  "twelve", "fifteen", "twenty", "thirty", "forty", "forty-five", "sixty", "ninety"]
    private static let values = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 15, 20, 30, 40, 45, 60, 90]

    /// Small letters, figures for numbers, one word for each unit, and repeats as "5 x".
    static func plain(_ text: String) -> String {
        var words = text.lowercased().replacing("’", with: "'").replacing("×", with: " x ").replacing("–", with: "-")
        for (word, value) in zip(numbers, values).reversed() {
            words.replace(try! Regex("\\b\(word)\\b"), with: "\(value)")
        }
        words.replace(#/\b(?:half a|a half|½) (mile|kilometer|kilometre|km)\b/#) { "0.5 \($0.1)" }
        words.replace(#/\bhalf an hour\b/#, with: "30 min")
        words.replace(#/\b(?:an?) (hour|minute|mile|kilometer|kilometre)\b/#) { "1 \($0.1)" }
        words.replace(#/(\d+) and a half\b/#) { "\($0.1).5" }
        // "3'" and "30''" as runners write them.
        words.replace(#/(\d)\s?(?:''|")/#) { "\($0.1) s" }
        words.replace(#/(\d)\s?'(?!\w)/#) { "\($0.1) min" }
        words.replace(#/(\d)\s?-?\s?(?:hours?|hrs?|h)\b/#) { "\($0.1) h" }
        words.replace(#/(\d)\s?-?\s?(?:minutes?|mins?)\b/#) { "\($0.1) min" }
        words.replace(#/(\d)\s?-?\s?(?:seconds?|secs?|s)\b/#) { "\($0.1) s" }
        words.replace(#/(\d)\s?-?\s?(?:miles?|mi)\b/#) { "\($0.1) mi" }
        words.replace(#/(\d)\s?-?\s?(?:kilometers?|kilometres?|kms?|k)\b/#) { "\($0.1) km" }
        words.replace(#/(\d)\s?-?\s?(?:meters?|metres?)\b/#) { "\($0.1) metres" }
        // A bare m: nobody runs five metres or for four hundred minutes.
        words.replace(#/(\d+)\s?m\b/#) { "\($0.1) \((Int($0.1) ?? 0) < 50 ? "min" : "metres")" }
        words.replace(#/(\d+)\s?(?:x|\*)\s?(?=\(|\d|[a-z])/#) { "\($0.1) x " }
        words.replace(#/(\d+) (?:times|rounds|sets|repeats|reps|intervals)(?: of)?:? (?=\(|\d)/#) { "\($0.1) x " }
        return words
    }

    static func sport(in words: String) -> Sport {
        if words.contains(#/\b(bike|bicycle|biking|ride|riding|cycle|cycling|spin)\b/#) { return .cycling }
        if words.contains(#/\b(row|rowing|erg)\b/#) { return .rowing }
        if words.contains(#/\b(hike|hiking)\b/#) { return .hiking }
        // Walking is also how runners rest.
        if words.contains(#/\b(walk|walking)\b/#), !words.contains(#/\b(run|running|jog|jogging|sprints?)\b/#) { return .walking }
        return .running
    }

    // MARK: The parts

    /// Nil when something with a number in it, or a repeat without steps, is not understood.
    static func parts(in words: String) -> [Workout.Part]? {
        var parts: [Workout.Part] = []
        /// The repeat that a recovery after it still belongs to.
        var isOpen = false
        var rest = Substring(words)
        while !rest.isEmpty {
            // "5 x (3 min hard, 2 min easy)"
            if let group = rest.prefixMatch(of: #/[\s,;.:]*(\d+) x \(([^()]*)\)/#) {
                guard let times = times(group.1), let steps = steps(in: String(group.2)), !steps.isEmpty else { return nil }
                parts.append(.repeated(times: times, steps: recovering(steps)))
                (rest, isOpen) = (rest[group.range.upperBound...], false)
                continue
            }
            let end = rest.firstMatch(of: #/
                [,;\n+] | \.(?!\d) | \/(?!\s?(?:mi|km|mile)\b) | \b(?:and\sthen|then|followed\sby|with|and)\b | (?=\d+\sx\s\()
                /#)
            let range = end.map(\.range), piece = String(rest[..<(range?.lowerBound ?? rest.endIndex)])
            guard piece.count < rest.count || range == nil else { return nil }
            rest = range.map { rest[$0.upperBound...] } ?? ""
            let trimmed = piece.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }

            // "3 min hard, 2 min easy, 5 times"
            if let again = trimmed.wholeMatch(of: #/(?:repeat(?:ed)?|do|all|this|that|\s)*(?:x )?(\d+) ?(?:x|times|rounds)?/#),
               !parts.isEmpty, trimmed.contains(#/x|times|rounds/#) {
                guard let times = times(again.1) else { return nil }
                var steps: [Step] = []
                while case .step(let step)? = parts.last, step.kind != .warmUp {
                    steps.insert(step, at: 0)
                    parts.removeLast()
                }
                guard !steps.isEmpty else { return nil }
                parts.append(.repeated(times: times, steps: recovering(steps)))
                isOpen = false
                continue
            }
            if let repeated = trimmed.firstMatch(of: #/(\d+) x (.+)/#) {
                guard let times = times(repeated.1), case .some(let step?) = step(in: String(repeated.2)) else { return nil }
                parts.append(.repeated(times: times, steps: [step]))
                isOpen = true
                continue
            }
            guard let found = step(in: trimmed) else { return nil }
            guard var step = found else { continue }  // words without a number say nothing
            if isOpen, case .repeated(let times, let steps)? = parts.last, step.kind != .warmUp, step.kind != .coolDown,
               step.kind != .go || isEasy(step) {
                if step.kind == .go { step = Step(.recover, step.length) }
                parts[parts.count - 1] = .repeated(times: times, steps: steps + [step])
            } else {
                parts.append(.step(step))
            }
            isOpen = false
        }
        return parts
    }

    private static func times(_ number: Substring) -> Int? { Int(number).flatMap { Workout.times.contains($0) ? $0 : nil } }

    private static func isEasy(_ step: Step) -> Bool { step.target == .zone(1) || step.target == .zone(2) }

    /// An easy step after a hard one in a repeat is there to recover.
    private static func recovering(_ steps: [Step]) -> [Step] {
        steps.enumerated().map { i, step in i > 0 && step.kind == .go && isEasy(step) ? Step(.recover, step.length) : step }
    }

    private static func steps(in words: String) -> [Step]? {
        var steps: [Step] = []
        for part in parts(in: words) ?? [] {
            guard case .step(let step) = part else { return nil }
            steps.append(step)
        }
        return steps
    }

    // MARK: One step

    /// Nil when it holds a number that nobody understands; nothing in it when it only is a word like "intervals".
    private static func step(in words: String) -> Step?? {
        var rest = words
        let target = target(in: &rest), kind = kind(in: rest), length = length(in: &rest)
        rest.replace(#/\b(zone|z) ?[1-5]\b/#, with: "")
        guard !rest.contains(#/\d/#) else { return nil }
        let isNamed = kind != .go || rest.contains(#/\blap\b/#)
        guard let length = length ?? (isNamed ? .lap : nil) else { return .some(nil) }
        return Step(kind, length, kind == .go || target.isSaid ? target.target : .free)
    }

    private static func kind(in words: String) -> Step.Kind {
        if words.contains(#/\bwarm/#) { return .warmUp }
        if words.contains(#/\bcool/#) { return .coolDown }
        if words.contains(#/\b(rest|resting|stand|standing|pause|break|off)\b/#) { return .rest }
        if words.contains(#/\b(recover|recovery|recovering|jog|jogging|float|between)\b/#) { return .recover }
        return .go
    }

    private static func length(in words: inout String) -> Step.Length? {
        if let match = words.firstMatch(of: #/(\d+(?:\.\d+)?) (mi|km|metres)\b/#), let number = Double(match.1) {
            words.removeSubrange(match.range)
            let metres = number * (match.2 == "mi" ? 1609.344 : match.2 == "km" ? 1000 : 1)
            return metres >= 1 ? .distance(metres: Int(metres.rounded())) : nil
        }
        var seconds = 0.0
        if let match = words.firstMatch(of: #/\b(\d+):(\d\d)(?::(\d\d))?(?: (?:min|h))?\b/#) {
            words.removeSubrange(match.range)
            let parts = [match.1, match.2, match.3 ?? ""].compactMap { Double($0) }
            seconds = parts.reduce(0) { $0 * 60 + $1 }
        } else {
            for (unit, size) in [("h", 3600.0), ("min", 60), ("s", 1)] {
                let amount = try! Regex<(Substring, Substring)>("(\\d+(?:\\.\\d+)?) \(unit)\\b")
                guard let match = words.firstMatch(of: amount) else { continue }
                seconds += (Double(match.output.1) ?? 0) * size
                words.removeSubrange(match.range)
            }
        }
        return seconds >= 1 ? .time(seconds: Int(seconds.rounded())) : nil
    }

    /// `isSaid`: as a zone or a pace, not only as "hard".
    private static func target(in words: inout String) -> (target: Step.Target, isSaid: Bool) {
        if let match = words.firstMatch(of: #/\b(?:zone|z) ?([1-5])\b/#), let zone = Int(match.1) { return (.zone(zone), true) }
        // "at 8:00 /mi", "7:50-8:10 per mile", "5:00 min/km"
        if let match = words.firstMatch(of: #/
            (?:(?:at|@)\s)? (\d+):(\d\d) (?:\s?(?:-|to)\s?(\d+):(\d\d))?
            \s?(?:min)?\s?(?:\/|per|a)\s?(?:1\s)? (mi|mile|km|kilometer|kilometre|k)\b
            /#) {
            words.removeSubrange(match.range)
            let metres = match.5.hasPrefix("m") ? 1609.344 : 1000
            func seconds(_ minutes: Substring?, _ rest: Substring?) -> Double? {
                guard let minutes, let rest, let a = Double(minutes), let b = Double(rest) else { return nil }
                return a * 60 + b
            }
            let first = seconds(match.1, match.2) ?? 0, second = seconds(match.3, match.4)
            // One pace alone means about that: ten seconds to both sides.
            let around = second == nil ? 10.0 : 0
            let fast = min(first, second ?? first) - around, slow = max(first, second ?? first) + around
            if fast >= 60 { return (.pace(slow: metres / slow, fast: metres / fast), true) }
        }
        if words.contains(#/\b(sprints?|all[ -]?out|max|maximum|very hard)\b/#) { return (.zone(5), false) }
        if words.contains(#/\b(hard|fast|tempo|threshold|intense|strong)\b/#) { return (.zone(4), false) }
        if words.contains(#/\b(steady|moderate|medium|brisk)\b/#) { return (.zone(3), false) }
        return (words.contains(#/\b(easy|slow|slowly|gentle|light|relaxed)\b/#) ? .zone(2) : .free, false)
    }

    // MARK: Its name

    static func name(_ parts: [Workout.Part], _ sport: Sport) -> String {
        for case .repeated(let times, let steps) in parts {
            if let first = steps.first, let length = said(first.length) { return "\(times) x \(length)" }
        }
        let main = parts.compactMap { part -> String? in
            if case .step(let step) = part, step.kind == .go { said(step.length) } else { nil }
        }
        let name = switch sport {
        case .cycling: "Ride"
        case .walking: "Walk"
        case .hiking: "Hike"
        case .rowing: "Row"
        default: "Run"
        }
        return main.count == 1 ? "\(name) \(main[0])" : name
    }

    private static func number(_ value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "en_US")))
    }

    private static func said(_ length: Step.Length) -> String? {
        switch length {
        case .time(let seconds):
            let hours = seconds / 3600, minutes = seconds % 3600 / 60, rest = seconds % 60
            if hours > 0 { return minutes == 0 ? "\(hours) h" : "\(hours) h \(minutes) min" }
            return rest == 0 ? "\(minutes) min" : minutes == 0 ? "\(rest) s" : "\(minutes):\(rest < 10 ? "0" : "")\(rest)"
        case .distance(let metres):
            let miles = Double(metres) / 1609.344, whole = (miles * 4).rounded() / 4
            // 400 m is not a quarter of a mile.
            if whole >= 0.25, abs(miles - whole) < 0.0005 { return "\(number(whole)) mi" }
            return metres < 1000 || metres % 100 != 0 ? "\(metres) m" : "\(number(Double(metres) / 1000)) km"
        case .lap: return nil
        }
    }
}
