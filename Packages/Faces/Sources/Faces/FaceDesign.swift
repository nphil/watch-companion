import Foundation

/// A watch face as it was designed, before anyone chose anything.
public struct FaceDesign: Hashable, Sendable, Identifiable {
    /// A place on the face where the person chooses what stands there.
    public struct Slot: Hashable, Sendable, Identifiable {
        public var id: String
        /// For people: "Round window".
        public var name: String
        /// Value words, the designer's choice first.
        public var values: [String]

        /// A value of the home may stand here.
        public var takesHome: Bool { values.contains(where: FaceValue.homeWords.contains) }
    }

    public let id: String
    public let name: String
    public let group: String
    /// The lowest build of the watch's half that can draw it.
    public let needs: Int
    /// The ground it was designed on.
    public let isBlack: Bool
    /// In the order the face draws them.
    public let slots: [Slot]
    /// The whole design as JSON, for the picture engine.
    public let source: String
    let elements: [JSONValue]

    /// Nil for one that makes no sense, or that this app could not turn into bytes.
    init?(_ value: JSONValue) {
        guard let fields = value.object, fields["face"]?.number == 1,
              let id = fields["id"]?.string, !id.isEmpty, id.utf8.count < 32,
              id.utf8.allSatisfy({ (0x30...0x39).contains($0) || (0x61...0x7a).contains($0) }),
              let name = fields["name"]?.string, let elements = fields["elements"]?.array,
              let needs = fields["needs"]?.number.flatMap(Int.init(exactly:)), (1...255).contains(needs),
              let data = try? JSONEncoder().encode(value) else { return nil }
        self.id = id
        self.name = name
        self.needs = needs
        self.elements = elements
        group = fields["group"]?.string ?? ""
        isBlack = fields["ground"]?.string == "black"
        source = String(decoding: data, as: UTF8.self)
        var written: [String: Slot] = [:]
        for (id, slot) in fields["slots"]?.object ?? [:] {
            guard let values = slot.object?["of"]?.array?.compactMap(\.string), !values.isEmpty else { return nil }
            written[id] = Slot(id: id, name: slot.object?["name"]?.string ?? "", values: values)
        }
        var slots: [Slot] = []
        for reference in elements.flatMap({ Self.references($0.object?["of"]) }) {
            if let word = reference.string, let slot = written.removeValue(forKey: word) { slots.append(slot) }
        }
        self.slots = slots
        guard (try? payload(FaceChoices())) != nil else { return nil }
    }

    /// What an element shows: value words, slots, or fixed texts.
    static func references(_ value: JSONValue?) -> [JSONValue] {
        switch value {
        case nil: []
        case .array(let several): several
        case let one?: [one]
        }
    }

    /// The designs of a list, `{"format": 1, "faces": [...]}`. Ones that make no sense are left out.
    static func list(_ data: Data) -> (format: Int, designs: [FaceDesign])? {
        struct Written: Decodable { var format: Int, faces: [JSONValue]? }
        guard let written = try? JSONDecoder().decode(Written.self, from: data) else { return nil }
        return (written.format, (written.faces ?? []).compactMap(FaceDesign.init))
    }
}

/// What a person chose for one design. What is missing is the design's own.
public struct FaceChoices: Codable, Hashable, Sendable {
    /// A value word for each slot.
    public var slots: [String: String]
    public var isBlack: Bool?

    public init(slots: [String: String] = [:], isBlack: Bool? = nil) {
        (self.slots, self.isBlack) = (slots, isBlack)
    }

    /// In the words the watch knows, with the IDs of the chosen values of the home: the first of them stands as `home1`,
    /// and so on. A slot that does not list the word it would get shows the designer's own value.
    public func numbered(_ design: FaceDesign) -> (choices: FaceChoices, home: [String]) {
        var choices = self, home: [String] = []
        for slot in design.slots {
            guard let id = slots[slot.id].flatMap(FaceValue.homeID) else { continue }
            let place = home.firstIndex(of: id) ?? home.count
            if place == home.count { home.append(id) }
            choices.slots[slot.id] = "home\(place + 1)"
        }
        return (choices, home)
    }
}

/// The words for what can stand on a face.
public enum FaceValue {
    /// Its name for people. Nil for a value this app has nothing for yet, or does not know: it is not offered.
    public static func title(_ word: String) -> String? { titles[word] }

    /// These words in the groups people look for them in. `none` is in no group.
    public static func grouped(_ words: [String]) -> [(name: String, words: [String])] {
        groups.map { group in (group.name, group.values.map(\.key).filter(words.contains)) }.filter { !$0.words.isEmpty }
    }

    /// The watch's words for values of the home, one for each place it has for them.
    static let homeWords = (1...8).map { "home\($0)" }

    /// The choice of a value of the home. It is kept by the value's ID and gets one of the watch's words as a face is
    /// written.
    public static func home(_ id: String) -> String { "home:" + id }
    public static func homeID(_ word: String) -> String? { word.hasPrefix("home:") ? String(word.dropFirst(5)) : nil }

    private static let groups: [(name: String, values: KeyValuePairs<String, String>)] = [
        ("Body", ["pulse": "Heart rate", "energy": "Energy", "stress": "Stress", "steps": "Steps", "floors": "Floors",
                  "calories": "Calories", "distance": "Distance", "recovery": "Recovery"]),
        ("Day", ["words": "Briefing", "event": "Next event", "date": "Date", "weekday": "Weekday", "day": "Day", "month": "Month", "week": "Week",
                 "seconds": "Seconds", "ampm": "AM or PM", "zone": "Second city", "sun": "Next sunrise or sunset",
                 "sunrise": "Sunrise", "sunset": "Sunset", "light": "Daylight left", "moon": "Moon"]),
        ("Weather", ["weather": "Weather", "temperature": "Temperature", "rain": "Rain", "wind": "Wind"]),
        ("Outdoors", ["altitude": "Elevation", "climb": "Climb", "pressure": "Pressure"]),
        ("Watch", ["battery": "Battery", "days": "Days left", "solar": "Solar", "messages": "Messages", "alarms": "Alarms"]),
    ]
    private static let titles = Dictionary(uniqueKeysWithValues: groups.flatMap { $0.values.map { ($0.key, $0.value) } })
        .merging(["none": "Nothing"]) { $1 }
}
