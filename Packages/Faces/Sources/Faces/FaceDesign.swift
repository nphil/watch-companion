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
}

/// The words for what can stand on a face.
public enum FaceValue {
    /// Its name for people. Nil for a value this app has nothing for yet, or does not know: it is not offered.
    public static func title(_ word: String) -> String? { titles[word] }

    private static let titles = [
        "none": "Nothing", "pulse": "Heart rate", "energy": "Energy", "stress": "Stress", "steps": "Steps",
        "floors": "Floors", "calories": "Calories", "distance": "Distance", "recovery": "Recovery",
        "battery": "Battery", "days": "Days left", "solar": "Solar", "altitude": "Elevation", "climb": "Climb",
        "pressure": "Pressure", "date": "Date", "weekday": "Weekday", "day": "Day", "month": "Month", "week": "Week",
        "seconds": "Seconds", "ampm": "AM or PM", "sunrise": "Sunrise", "sunset": "Sunset", "sun": "Next sunrise or sunset",
        "light": "Daylight left", "weather": "Weather", "temperature": "Temperature", "rain": "Rain", "wind": "Wind",
        "event": "Next event", "messages": "Messages", "alarms": "Alarms", "moon": "Moon", "zone": "Second city",
    ]
}
