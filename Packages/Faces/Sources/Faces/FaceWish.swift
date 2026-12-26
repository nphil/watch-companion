import Foundation

/// A design that fits somebody's own words, with what stands in each of its places.
public struct WishedFace: Hashable, Sendable, Identifiable {
    public var design: FaceDesign
    /// Every slot, also those nobody spoke of.
    public var choices: FaceChoices
    /// The second city, when one was named.
    public var city: FaceCity?
    /// What was asked for and has no place on this design, as people call it.
    public var missing: [String]
    public var id: String { design.id }
}

/// Reads a watch face from somebody's own words: "mountains with my heart rate, sunset bottom right, white". By rules, not
/// by a language model: words that are not known here are passed over.
struct FaceWish {
    private enum Meaning {
        /// Value words, the one meant first, then what comes close.
        case value([String])
        case city(FaceCity)
        /// A word of the slots' names.
        case place(String)
        /// A design by its ID, its group, or something it draws.
        case look([String])
        case ground(isBlack: Bool)
        /// Nothing besides what was asked for.
        case bare
    }

    struct Want: Equatable {
        var words: [String], name: String, places: Set<String> = []
    }

    private(set) var wants: [Want] = []
    private var unwanted: Set<String> = []
    private var looks: [String] = []
    private var isBlack: Bool?
    private var isBare = false
    private var city: FaceCity?

    /// The most faces an answer has.
    private static let most = 4

    // MARK: The words

    init(_ text: String, designs: [FaceDesign], home: [FaceHome]) {
        var own: [String: [Meaning]] = [:]
        for value in home { own[Self.phrase(value.name), default: []] = [.value([FaceValue.home(value.id)])] }
        let names = Dictionary(designs.map { (Self.phrase($0.name), $0.id) }) { first, _ in first }
        let homeNames = Dictionary(home.map { (FaceValue.home($0.id), $0.name) }) { first, _ in first }

        let words = Self.words(text)
        var isNot = false, places: Set<String> = [], first = 0, i = 0
        /// A place belongs to the values said with it, or to the one before: "sunset, bottom left".
        func close() {
            if first == wants.count, !places.isEmpty, first > 0 { first -= 1 }
            for k in first..<wants.count { wants[k].places.formUnion(places) }
            (places, first) = ([], wants.count)
        }
        while i < words.count {
            if Self.breaks.contains(words[i]) {
                close()
                if words[i] != "and" { isNot = false }
                i += 1
                continue
            }
            if Self.negations.contains(words[i]) { isNot = true }
            var found: [Meaning] = [], length = min(5, words.count - i)
            while length > 0 {
                let phrase = words[i..<i + length].joined(separator: " ")
                found = Self.known[phrase] ?? own[phrase] ?? []
                if let id = names[phrase] { found.append(.look([id])) }
                if !found.isEmpty { break }
                length -= 1
            }
            i += max(1, length)
            for meaning in found {
                switch meaning {
                case .value(let words) where isNot: unwanted.formUnion(words.prefix(1))
                case .value(let words):
                    guard !wants.contains(where: { $0.words == words }) else { continue }
                    wants.append(Want(words: words, name: homeNames[words[0]] ?? FaceValue.title(words[0]) ?? ""))
                case .ground(let isBlack): self.isBlack = isBlack != isNot
                case _ where isNot: break
                case .city(let city):
                    self.city = city
                    if !wants.contains(where: { $0.words == ["zone"] }) { wants.append(Want(words: ["zone"], name: city.name)) }
                case .place(let place): places.insert(place)
                case .look(let traits): looks += traits
                case .bare: isBare = true
                }
            }
        }
        close()
    }

    private static let breaks: Set<String> = ["|", "and", "with", "but", "plus"]
    private static let negations: Set<String> = ["no", "not", "without", "hide"]

    /// Small letters without accents, and "|" where a sentence pauses.
    private static func words(_ text: String) -> [String] {
        var words: [String] = [], word = ""
        func end() {
            if !word.isEmpty { words.append(word) }
            word = ""
        }
        for letter in text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased() {
            if letter.isLetter || letter.isNumber {
                word.append(letter)
            } else if letter != "'", letter != "’" {
                end()
                if ",;.:!&+\n".contains(letter) { words.append("|") }
            }
        }
        end()
        return words
    }

    private static func phrase(_ text: String) -> String { words(text).filter { $0 != "|" }.joined(separator: " ") }

    // MARK: What they mean

    private static let known: [String: [Meaning]] = {
        var known: [String: [Meaning]] = [:]
        for city in FaceCity.all where !["Center", "Easter", "Midway", "Wake"].contains(city.name) {
            known[phrase(city.name)] = known[phrase(city.name)] ?? [.city(city)]
        }
        // Over the cities: some zones have the names of plain things.
        for (phrases, meanings) in table {
            for phrase in phrases.split(separator: ", ") { known[String(phrase)] = meanings }
        }
        return known
    }()

    private static let table: [(String, [Meaning])] = [
        ("heart rate, heart, heartbeat, pulse, hr, bpm", [.value(["pulse"])]),
        ("body battery, energy, energy level", [.value(["energy"])]),
        ("stress, stress level", [.value(["stress"])]),
        ("steps, step count, step counter", [.value(["steps"])]),
        ("floors, floors climbed, stairs", [.value(["floors"])]),
        ("calories, calorie, kcal", [.value(["calories"])]),
        ("distance, miles, kilometers, kilometres, km", [.value(["distance"])]),
        ("recovery, recovery time", [.value(["recovery"])]),
        ("briefing", [.value(["words"])]),
        ("event, events, next event, appointment, appointments, next appointment, meeting, meetings, next meeting, calendar",
         [.value(["event"])]),
        ("date, day of the week, weekday, day of the month, month", [.value(["date"])]),
        ("week, week number, calendar week", [.value(["week"])]),
        ("seconds, second hand", [.value(["seconds"])]),
        ("second city, other city, second time, second time zone, other time zone, time zone, world time", [.value(["zone"])]),
        ("sun, sunrise, sunset, sunrise and sunset, sunrise or sunset, sunset and sunrise", [.value(["sun"])]),
        ("daylight, daylight left, light left, hours of light, hours of daylight", [.value(["light", "sun"])]),
        ("moon, moon phase, phase of the moon", [.value(["moon"])]),
        ("weather, forecast", [.value(["weather", "temperature"])]),
        ("temperature, temp, temps, degrees", [.value(["temperature", "weather"])]),
        ("rain, chance of rain, umbrella", [.value(["rain"])]),
        ("wind, wind speed", [.value(["wind"])]),
        ("elevation, altitude", [.value(["altitude"])]),
        ("climb, ascent", [.value(["climb"])]),
        ("pressure, air pressure", [.value(["pressure"])]),
        ("battery, battery level, charge", [.value(["battery", "days"])]),
        ("days left, battery days, battery life, days of battery", [.value(["days", "battery"])]),
        ("solar, solar intensity", [.value(["solar"])]),
        ("messages, message, notifications, texts, unread messages", [.value(["messages"])]),
        ("alarm, alarms", [.value(["alarms"])]),

        ("round window, little window, small window, window, circle, small circle, corner, top right corner", [.place("window")]),
        ("left, left side", [.place("left")]), ("right, right side", [.place("right")]),
        ("top, above", [.place("top")]), ("bottom", [.place("bottom")]),
        ("middle, center, centre", [.place("middle")]), ("under, below, beneath", [.place("under")]),

        ("white, light, bright, white background, light background", [.ground(isBlack: false)]),
        ("black, dark, black background, dark background", [.ground(isBlack: true)]),
        ("only, just, nothing else, nothing more", [.bare]),
        ("simple, minimal, minimalist, clean, plain, quiet, calm", [.look(["digits", "opera"]), .bare]),

        ("hands, analog, analogue, analog dial, analog clock, watch hands, pointers", [.look(["hands"])]),
        ("digital, digital watch", [.look(["Digital"])]),
        ("seven segment, segments, lcd, retro, eighties, 80s, old school", [.look(["quartz"])]),
        ("big, large, huge, big time, big numbers, big digits, large numbers, easy to read, readable", [.look(["digits", "deco"])]),
        ("mountain, mountains, peak, peaks, alps, hills, summit, ridge", [.look(["ridge", "contour"])]),
        ("tent, camping, campsite, forest, trees, firs, woods", [.look(["camp"])]),
        ("topo, topo map, topographic, topographic map, contour lines, contours", [.look(["contour"])]),
        ("map", [.look(["contour", "world"])]),
        ("world map, map of the world, globe, earth, travel, traveling, travelling", [.look(["world"])]),
        ("art deco, theatre, theater, twenties, 1920s", [.look(["deco"])]),
        ("elegant, dressy, fancy, dinner, formal, evening", [.look(["Evening"])]),
        ("hike, hiking, trail, outdoor, outdoors, nature, adventure", [.look(["Outdoor"])]),
        ("classic", [.look(["Classic"])]),
        ("gauge, gauges, needle, dials, instrument, cockpit, storm", [.look(["barometer"])]),
        ("bars, ring, graph, chart, curve", [.look(["ring", "graph"])]),
        ("sun path, path of the sun, suns path", [.look(["sun", "orb"])]),
    ]

    // MARK: The faces

    /// The designs that fit best, each filled in. Empty when none of the words said anything.
    func faces(of designs: [FaceDesign], missing unknown: Set<String>) -> [WishedFace] {
        let isAnything = !wants.isEmpty || !unwanted.isEmpty || !looks.isEmpty || isBlack != nil || isBare
        guard isAnything else { return [] }
        var fits = designs.map { design in (design, look: look(of: design), places: places(on: design)) }
        // A look counts only where a design has it.
        if fits.contains(where: { $0.look > 0 }) { fits.removeAll { $0.look == 0 } }
        guard let placed = fits.map({ $0.places.placed }).max() else { return [] }
        return fits.enumerated().filter { $0.element.places.placed == placed }
            .sorted { a, b in
                (-a.element.look, -a.element.places.score, a.offset) < (-b.element.look, -b.element.places.score, b.offset)
            }
            .prefix(Self.most)
            .map { _, fit in
                WishedFace(design: fit.0, choices: choices(fit.places.words, on: fit.0, unknown), city: city,
                           missing: zip(wants, fit.places.slots).filter { $0.1 == nil }.map(\.0.name))
            }
    }

    private func look(of design: FaceDesign) -> Int {
        let draws = Set(design.elements.compactMap { $0.object?["draw"]?.string })
        return looks.reduce(0) { sum, look in
            sum + (look == design.id ? 2 : look == design.group || draws.contains(look) ? 1 : 0)
        }
    }

    private struct Places {
        var score = 0
        /// Where each want stands, and the word it got there.
        var slots: [Int?] = [], words: [Int: String] = [:]
        var placed: Int { words.count }
    }

    /// The best way to give every want a slot of its own.
    private func places(on design: FaceDesign) -> Places {
        let slots = design.slots.map { (slot: $0, values: FaceShelf.values(of: $0), name: Set(Self.words($0.name))) }
        // The best way so far for each set of taken slots.
        var best = [Places?](repeating: nil, count: 1 << slots.count)
        best[0] = Places()
        for (k, want) in wants.enumerated() {
            var next = best.map { way in way.map { Places(score: $0.score, slots: $0.slots + [nil], words: $0.words) } }
            for (taken, way) in best.enumerated() {
                guard let way else { continue }
                for (i, slot) in slots.enumerated() where taken & 1 << i == 0 {
                    guard let word = want.words.first(where: {
                        slot.values.contains($0) || slot.slot.takesHome && FaceValue.homeID($0) != nil
                    }) else { continue }
                    var score = way.score + 1000 + 50 * want.places.intersection(slot.name).count
                    if word != want.words[0] { score -= 10 }
                    if word == slot.values.first { score += 5 }
                    // What cannot be empty is filled first where nothing else should stand.
                    if isBare, !slot.values.contains("none") { score += 20 }
                    if k == 0, slot.name.contains("window") { score += 1 }
                    guard score > next[taken | 1 << i]?.score ?? -1 else { continue }
                    var words = way.words
                    words[i] = word
                    next[taken | 1 << i] = Places(score: score, slots: way.slots + [i], words: words)
                }
            }
            best = next
        }
        return best.compactMap(\.self).reduce(Places(slots: wants.map { _ in nil })) { $1.score > $0.score ? $1 : $0 }
    }

    /// The other slots keep the designer's value, unless it is not wanted or stands elsewhere already.
    private func choices(_ words: [Int: String], on design: FaceDesign, _ unknown: Set<String>) -> FaceChoices {
        var choices = FaceChoices(isBlack: isBlack ?? design.isBlack), used = Set(words.values)
        for (i, slot) in design.slots.enumerated() {
            let values = FaceShelf.values(of: slot), usual = values.first { !unknown.contains($0) }
            var word = words[i]
            if word == nil, values.contains("none"), isBare || usual.map(unwanted.contains) == true { word = "none" }
            word = word ?? values.first { !unknown.contains($0) && !unwanted.contains($0) && !used.contains($0) } ?? values.first
            guard let word else { continue }
            choices.slots[slot.id] = word
            if word != "none" { used.insert(word) }
        }
        return choices
    }
}
