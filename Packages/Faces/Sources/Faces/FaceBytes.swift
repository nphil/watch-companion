import Foundation

/// What the watch draws from, byte by byte. The layout is described in `watch/face/tools/face.mjs` of the notes
/// repository, whose own bytes the tests compare with: change it there first.
struct FaceError: Error { var words: String }

extension FaceDesign {
    /// The design with these choices. `number` is what the watch says when it is asked which face it shows.
    func payload(_ choices: FaceChoices, is12Hour: Bool = true, number: UInt8 = 0) throws(FaceError) -> [UInt8] {
        var texts: [String] = []
        var records: [UInt8] = []
        for element in elements {
            guard let fields = element.object else { throw FaceError(words: "an element is no object") }
            var record = Element(fields: fields, values: chosen(Self.references(fields["of"]), choices))
            try record.write(&texts)
            if record.bytes.count < 256 {
                records.append(UInt8(record.bytes.count))
            } else {
                records += [0] + word16(record.bytes.count)
            }
            records += record.bytes
        }
        let flags: UInt8 = (choices.isBlack ?? isBlack ? 1 : 0) | (is12Hour ? 2 : 0) | 4
        var result = [UInt8(needs), number]
        result += try text(id)
        result += [flags, try byte(elements.count)]
        result += records
        result.append(try byte(texts.count))
        for one in texts { result += try text(one) }
        return result
    }

    private func chosen(_ references: [JSONValue], _ choices: FaceChoices) -> [JSONValue] {
        references.map { reference in
            guard let word = reference.string, let slot = slots.first(where: { $0.id == word }) else { return reference }
            let choice = choices.slots[word]
            return .string(choice.flatMap { slot.values.contains($0) ? $0 : nil } ?? slot.values[0])
        }
    }
}

/// A value of the home, as Home Assistant words it. `text` is nil while it is unknown there.
public struct FaceHome: Equatable, Sendable, Identifiable {
    public var id, name: String
    public var text: String?
    public init(id: String, name: String, text: String? = nil) { (self.id, self.name, self.text) = (id, name, text) }

    /// What stands there, on the watch and in the pictures.
    public var shown: String { text ?? "--" }
}

extension [FaceHome] {
    /// For `home1`, `home2` and so on: the value of each ID, nil for one that is not offered any more.
    public func placed(_ ids: [String]) -> [FaceHome?] { ids.prefix(FaceValue.homeWords.count).map { id in first { $0.id == id } } }
}

/// What the phone knows and the watch does not.
public struct FaceValues: Equatable, Sendable {
    public struct Event: Equatable, Sendable {
        /// Minute of the day.
        public var at: Int
        public var name: String
        public init(at: Int, name: String) { (self.at, self.name) = (at, name) }
    }

    public var event: Event?
    /// Every value of the home there is now.
    public var home: [FaceHome]
    /// What the phone has to say, in one short line.
    public var words: String?
    var city: FaceCity?

    public init(event: Event? = nil, home: [FaceHome] = [], words: String? = nil) {
        (self.event, self.home, self.words) = (event, home, words)
    }

    /// The count of the values and then each of them. `ids` are the values of the home the face shows.
    func payload(home ids: [String] = []) throws(FaceError) -> [UInt8] {
        var entries: [[UInt8]] = []
        if let event {
            let name = short(event.name, 60)
            entries.append([30, name.isEmpty ? 1 : 3] + word16(event.at) + (name.isEmpty ? [] : try text(name)))
        }
        for (place, one) in home.placed(ids).enumerated() {
            guard let one else { continue }
            entries.append([UInt8(40 + place), 6] + (try text(short(one.name, 30))) + (try text(short(one.shown, 30))))
        }
        if let words, !words.isEmpty { entries.append([48, 2] + (try text(short(words, 40)))) }
        if let city {
            entries.append([34, 3] + word16(city.offset) + (try text(short(city.name, 30))))
        }
        return [UInt8(entries.count)] + entries.joined()
    }

    /// Whole characters, at most so many bytes. The watch's fonts have one kind of space.
    private func short(_ name: String, _ most: Int) -> String {
        var name = String(name.map { $0.isWhitespace ? " " : $0 })
        while name.utf8.count > most { name.removeLast() }
        return name
    }
}

enum FaceAnswer {
    static func bytes(design: [UInt8]?, values: [UInt8]?) -> [UInt8] {
        var result = Array("NF".utf8) + [1]
        for (kind, payload) in [("D", design), ("V", values)] {
            if let payload { result += Array(kind.utf8) + word16(payload.count) + payload }
        }
        return result
    }
}

private func byte(_ number: Int) throws(FaceError) -> UInt8 {
    guard let byte = UInt8(exactly: number) else { throw FaceError(words: "\(number) does not fit a byte") }
    return byte
}

private func word16(_ number: Int) -> [UInt8] {
    [UInt8(truncatingIfNeeded: number >> 8), UInt8(truncatingIfNeeded: number)]
}

private func text(_ string: String) throws(FaceError) -> [UInt8] { [try byte(string.utf8.count)] + string.utf8 }

private func code(_ word: String, in table: [String]) throws(FaceError) -> UInt8 {
    guard let place = table.firstIndex(of: word) else { throw FaceError(words: "\"\(word)\" is not known") }
    return UInt8(place)
}

/// One element on its way into bytes.
private struct Element {
    var fields: [String: JSONValue]
    /// What it shows, with every slot filled.
    var values: [JSONValue]
    var bytes: [UInt8] = []

    init(fields: [String: JSONValue], values: [JSONValue]) { (self.fields, self.values) = (fields, values) }

    mutating func write(_ texts: inout [String]) throws(FaceError) {
        let kind = word("draw") ?? ""
        let when = try code(word("when") ?? "always", in: Tables.when)
        let low: UInt8 = switch fields["low"] {
        case .bool(true): 1
        case .string("icon"): 2
        case .string("value"): 3
        default: 0
        }
        let edge = try number("edge", or: 0)
        bytes = [try code(kind, in: Tables.kinds), min(7, when) | (isOn("paper") ? 8 : 0) | low << 4 | (edge > 0 ? 64 : 0)]
        if edge > 0 { bytes.append(edge) }
        if when > 6 { bytes.append(when) }
        bytes += try body(kind, &texts)
    }

    private func body(_ kind: String, _ texts: inout [String]) throws(FaceError) -> [UInt8] {
        switch kind {
        case "line": try pair("from") + pair("to") + [number("width", or: 1), number("dots", or: 0)]
        case "arc": try place + [number("radius")] + angles + [number("width", or: 1), number("dots", or: 0)]
        case "disc": try place + [number("radius"), number("width", or: 0)]
        case "box": try place + pair("size") + [number("width", or: 0)]
        case "shape": try [number("width", or: 0)] + points
        case "path": try [number("width", or: 1), number("dots", or: 0)] + points
        case "picture", "map": try place + pair("size") + pixels
        case "marks": try place + marks
        case "moon": try place + [number("radius")]
        case "orb": try place + pair("size") + [number("radius")]
        case "week": try place + [number("step"), font("font")]
        case "daybar": try place + pair("size")
        case "text": try words(&texts)
        case "time": try place + [align, font("font"), code(word("part") ?? "all", in: Tables.parts)]
        case "hands": try hands
        case "icon": try place + [code(word("icon") ?? values.first?.string.flatMap { Tables.symbols[$0] } ?? "sun", in: Tables.icons)]
        case "window": [try value(at: 0), word("style") == "invert" ? 1 : 0]
        case "gauge": try [value(at: 0)] + place + [number("radius")] + angles + [number("width"), isOn("needle") ? 1 : 0]
        case "ring":
            try [measured(Tables.gauged)] + place + [number("radius"), number("length"), number("width"), number("every")] + ahead
        case "span": try [value(at: 0)] + place + [number("radius"), number("width")] + ahead
        case "graph":
            try [measured(Tables.graphed)] + place + pair("size")
                + [number("hours"), number("width"), code(word("style") ?? "line", in: Tables.graphs), isOn("mark") ? 1 : 0]
        case "sun": try place + pair("size") + [number("width"), word("times") == nil ? 255 : font("times")]
        default: throw FaceError(words: "\"\(kind)\" is not known")
        }
    }

    // MARK: Fields

    private func word(_ name: String) -> String? { fields[name]?.string }
    private func isOn(_ name: String) -> Bool { fields[name]?.isTrue ?? false }

    private func number(_ name: String, or otherwise: Int? = nil) throws(FaceError) -> UInt8 {
        guard let number = fields[name]?.number else {
            if let otherwise { return try byte(otherwise) }
            throw FaceError(words: "\"\(name)\" is missing")
        }
        return try whole(number)
    }

    private func whole(_ number: Double) throws(FaceError) -> UInt8 {
        guard let whole = UInt8(exactly: number) else { throw FaceError(words: "\(number) does not fit a byte") }
        return whole
    }

    private func pair(_ value: JSONValue?) throws(FaceError) -> [UInt8] {
        guard let pair = value?.array, pair.count == 2, let x = pair[0].number, let y = pair[1].number else {
            throw FaceError(words: "a pair of numbers is missing")
        }
        return [try whole(x), try whole(y)]
    }

    private func pair(_ name: String) throws(FaceError) -> [UInt8] { try pair(fields[name]) }

    private var place: [UInt8] { get throws(FaceError) { try pair("at") } }

    private var points: [UInt8] {
        get throws(FaceError) {
            let points = fields["points"]?.array ?? []
            var result = [try byte(points.count)]
            for point in points { result += try pair(point) }
            return result
        }
    }

    /// Clockwise from 12 o'clock; a whole turn stays 360.
    private func angle(_ degrees: Double) -> [UInt8] {
        let rest = degrees.truncatingRemainder(dividingBy: 360), turned = rest < 0 ? rest + 360 : rest
        return word16(turned == 0 && degrees != 0 ? 360 : Int(turned))
    }

    private var angles: [UInt8] {
        get throws(FaceError) {
            guard let from = fields["from"]?.number, let to = fields["to"]?.number else { throw FaceError(words: "an angle is missing") }
            return angle(from) + angle(to)
        }
    }

    private var ahead: [UInt8] {
        get throws(FaceError) {
            guard let ahead = fields["ahead"]?.number, let whole = UInt16(exactly: ahead) else { throw FaceError(words: "\"ahead\" is missing") }
            return word16(Int(whole))
        }
    }

    private var align: UInt8 { get throws(FaceError) { try code(word("align") ?? "center", in: Tables.align) } }
    private func font(_ name: String) throws(FaceError) -> UInt8 { try code(word(name) ?? "", in: Tables.fonts) }

    private var marks: [UInt8] {
        get throws(FaceError) {
            let from = fields["from"]?.number ?? 0, to = fields["to"]?.number ?? from + 360
            return try [number("radius"), number("length", or: 0), number("width"), number("count"), number("skip", or: 0),
                        code(word("style") ?? "line", in: ["line", "dot"])] + angle(from) + angle(to)
        }
    }

    private var hands: [UInt8] {
        get throws(FaceError) {
            let sizes = try place + pair("length") + pair("width")
            return try sizes + [isOn("seconds") ? 1 : 0, code(word("style") ?? "line", in: Tables.hands),
                                number("tail", or: 0), number("hub", or: 0)]
        }
    }

    /// Rows of pixels, given as hexadecimal digits, as the rectangles that cover them: each row's runs, joined to the row
    /// above where one stands there just as wide. The watch fills them; going through single pixels takes it too long.
    private var pixels: [UInt8] {
        get throws(FaceError) {
            let size = try pair("size"), rows = fields["rows"]?.array ?? []
            var covers: [(x: Int, y: Int, width: Int, height: Int)] = []
            /// The runs of the row above, and which rectangle each belongs to.
            var above: [Range<Int>: Int] = [:]
            for (y, row) in rows.prefix(Int(size[1])).enumerated() {
                var lit: [Bool] = []
                for digit in (row.string ?? "").utf8 {
                    guard let four = Character(UnicodeScalar(digit)).hexDigitValue else {
                        throw FaceError(words: "a row of a picture is no hexadecimal number")
                    }
                    lit += [8, 4, 2, 1].map { four & $0 != 0 }
                }
                let width = min(lit.count, Int(size[0]))
                var here: [Range<Int>: Int] = [:], x = 0
                while x < width {
                    guard lit[x] else { x += 1; continue }
                    let run = x..<(lit[x..<width].firstIndex(of: false) ?? width)
                    if let place = above[run] {
                        covers[place].height += 1
                        here[run] = place
                    } else {
                        here[run] = covers.count
                        covers.append((x, y, run.count, 1))
                    }
                    x = run.upperBound
                }
                above = here
            }
            return word16(covers.count) + covers.flatMap { [UInt8($0.x), UInt8($0.y), UInt8($0.width), UInt8($0.height)] }
        }
    }

    // MARK: Values

    private func value(at place: Int) throws(FaceError) -> UInt8 {
        guard values.indices.contains(place), let word = values[place].string, let code = Tables.values[word] else {
            throw FaceError(words: "a value is not known")
        }
        return code
    }

    /// The value, or the pulse where it has no history to draw.
    private func measured(_ known: Set<String>) -> UInt8 {
        values.first?.string.flatMap { known.contains($0) ? Tables.values[$0] : nil } ?? 1
    }

    private func words(_ texts: inout [String]) throws(FaceError) -> [UInt8] {
        let form = try code(word("form") ?? "line", in: Tables.forms)
        var result = try place + [align, font("font"), number("fit", or: 0), form | (isOn("caps") ? 128 : 0), byte(values.count)]
        for i in values.indices {
            guard let text = values[i].object?["text"]?.string else {
                result.append(try value(at: i))
                continue
            }
            let place = texts.firstIndex(of: text) ?? texts.count
            if place == texts.count { texts.append(text) }
            result += [255, try byte(place)]
        }
        return result
    }
}

/// The words of the format; a word's place is its number.
private enum Tables {
    static let kinds = ["", "line", "arc", "disc", "box", "shape", "picture", "text", "time", "hands", "icon", "window", "gauge",
                        "ring", "span", "graph", "sun", "marks", "path", "moon", "orb", "week", "daybar", "map"]
    static let when = ["always", "rest", "raised", "day", "night", "away", "dawn", "dusk", "noon", "dark", "falling"]
    static let fonts = ["s", "m", "l", "b30", "round27", "round34", "round38", "round66", "thin34", "icons", "cell46", "seg40",
                        "seg18", "deco52", "roman"]
    static let align = ["center", "left", "right"]
    static let forms = ["line", "big", "small", "head", "sub"]
    static let parts = ["all", "hours", "minutes"]
    static let graphs = ["line", "bars", "area"]
    static let hands = ["line", "baton", "taper", "open", "outline"]
    static let icons = ["heart", "bolt", "steps", "stairs", "flame", "sun", "moon", "calendar", "mail", "bell", "mountain",
                        "thermometer", "wave", "drop", "wind", "house", "storm"]
    static let symbols = [
        "pulse": "heart", "energy": "bolt", "steps": "steps", "floors": "stairs", "calories": "flame", "event": "calendar",
        "messages": "mail", "alarms": "bell", "altitude": "mountain", "climb": "mountain", "temperature": "thermometer",
        "stress": "wave", "rain": "drop", "wind": "wind", "sunrise": "sun", "sunset": "sun", "sun": "sun", "weather": "sun",
        "home1": "house", "home2": "house", "home3": "house", "home4": "house", "home5": "house", "home6": "house",
        "home7": "house", "home8": "house",
    ]
    static let gauged: Set<String> = ["pulse", "energy", "stress", "battery", "steps", "pressure"]
    static let graphed: Set<String> = ["pulse", "energy", "stress", "pressure"]
    static let values: [String: UInt8] = [
        "none": 0, "pulse": 1, "energy": 2, "stress": 3, "steps": 4, "floors": 5, "calories": 6, "distance": 7, "recovery": 8,
        "battery": 9, "days": 10, "solar": 11, "altitude": 12, "climb": 13, "pressure": 14, "date": 15, "weekday": 16, "day": 17,
        "month": 18, "week": 19, "seconds": 20, "ampm": 21, "sunrise": 22, "sunset": 23, "sun": 24, "light": 25, "weather": 26,
        "temperature": 27, "rain": 28, "wind": 29, "event": 30, "messages": 31, "alarms": 32, "moon": 33, "zone": 34,
        "home1": 40, "home2": 41, "home3": 42, "home4": 43, "home5": 44, "home6": 45, "home7": 46, "home8": 47, "words": 48,
        "sleep": 49, "daylight": 50,
    ]
}
