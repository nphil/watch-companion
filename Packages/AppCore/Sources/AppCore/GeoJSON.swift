import Foundation
import WatchLink

/// A GeoJSON file as a route: its lines; its points are the marked places.
enum GeoJSON {
    static func route(_ data: Data) -> Route? {
        var parser = Parser(data)
        guard let top = parser.document() else { return nil }
        var reader = Reader()
        reader.read(top, [:])
        return reader.draft.route(reader.lines, waypoints: reader.waypoints,
                                  name: top["name"].text ?? top["properties"].title)
    }

    private struct Reader {
        var draft = RouteDraft()
        var lines: [RouteLine] = []
        var waypoints: [Route.Waypoint] = []

        /// A collection, a feature or a bare geometry; `about` are the properties of the feature around it.
        mutating func read(_ object: Value, _ about: Value.Object) {
            let about = Value.object(about)
            switch object["type"].text {
            case "FeatureCollection": for feature in object["features"].list { read(feature, [:]) }
            case "Feature":
                guard case .object(let own) = object["properties"] else {
                    read(object["geometry"], [:])
                    return
                }
                read(object["geometry"], own)
            case "GeometryCollection": for geometry in object["geometries"].list { read(geometry, about.fields) }
            case "LineString": add(object["coordinates"], about)
            case "MultiLineString": for part in object["coordinates"].list { add(part, about) }
            case "Point": mark(object["coordinates"], about)
            case "MultiPoint": for position in object["coordinates"].list { mark(position, about) }
            default: break
            }
        }

        private mutating func add(_ positions: Value, _ about: Value) {
            var line = RouteLine(name: about.title,
                                 kind: ["sport", "activity", "type"].lazy.compactMap { about[$0].text }.first ?? "")
            line.points.reserveCapacity(positions.list.count)
            for position in positions.list {
                if let point = point(position) { line.add(point) }
            }
            line.points.dropZeroHeights()
            lines.append(line)
        }

        private mutating func mark(_ position: Value, _ about: Value) {
            guard let point = point(position) else { return }
            waypoints.append(Cue.waypoint(at: point, name: about.title,
                                          notes: ["cmt", "desc", "description"].compactMap { about[$0].text },
                                          symbols: ["sym", "marker-symbol", "type"].compactMap { about[$0].text }))
        }

        private mutating func point(_ value: Value) -> Route.Point? {
            guard case .position(let longitude, let latitude, let height) = value else { return nil }
            return draft.point(latitude: latitude, longitude: longitude, height: height)
        }
    }

    /// JSON, as far as GeoJSON needs it. A list that starts with a number is one `position`, so that a long line takes
    /// no more room than its points.
    private indirect enum Value {
        typealias Object = [String: Value]
        case object(Object), list([Value]), string(String), position(Double, Double, Double?), other

        subscript(key: String) -> Value { fields[key] ?? .other }
        var fields: Object { if case .object(let fields) = self { fields } else { [:] } }
        var list: [Value] { if case .list(let list) = self { list } else { [] } }
        var text: String? { if case .string(let text) = self, !text.isEmpty { text } else { nil } }
        var title: String { self["name"].text ?? self["title"].text ?? "" }
    }

    private struct Parser {
        /// Far more than a route needs; past these a file is only there to use up memory or the stack.
        private static let deepest = 64, most = 700_000

        private let bytes: Data
        private var at: Data.Index
        private var values = 0

        init(_ data: Data) {
            bytes = data
            at = data.startIndex
            if data.starts(with: [0xEF, 0xBB, 0xBF]) { at += 3 }
        }

        /// The one object of the file, with nothing after it.
        mutating func document() -> Value? {
            guard let value = value(depth: 0), peek() == nil else { return nil }
            return value
        }

        /// The next sign that is no white space.
        private mutating func peek() -> UInt8? {
            while at < bytes.endIndex {
                let byte = bytes[at]
                guard byte == 32 || byte == 10 || byte == 13 || byte == 9 else { return byte }
                at += 1
            }
            return nil
        }

        private mutating func skip(_ sign: Unicode.Scalar) -> Bool {
            guard peek() == UInt8(ascii: sign) else { return false }
            at += 1
            return true
        }

        private mutating func value(depth: Int) -> Value? {
            values += 1
            guard depth < Self.deepest, values <= Self.most, let first = peek() else { return nil }
            switch first {
            case UInt8(ascii: "{"):
                at += 1
                var fields: Value.Object = [:]
                if skip("}") { return .object(fields) }
                repeat {
                    guard peek() == UInt8(ascii: "\""), let key = string(), skip(":"),
                          let value = value(depth: depth + 1) else { return nil }
                    fields[key] = value
                } while skip(",")
                return skip("}") ? .object(fields) : nil
            case UInt8(ascii: "["):
                at += 1
                if skip("]") { return .list([]) }
                if let next = peek(), Self.startsNumber(next) { return position() }
                var list: [Value] = []
                repeat {
                    guard let value = value(depth: depth + 1) else { return nil }
                    list.append(value)
                } while skip(",")
                return skip("]") ? .list(list) : nil
            case UInt8(ascii: "\""): return string().map(Value.string)
            case UInt8(ascii: "t"): return word("true")
            case UInt8(ascii: "f"): return word("false")
            case UInt8(ascii: "n"): return word("null")
            default: return number() == nil ? nil : .other
            }
        }

        /// The rest of a list of numbers: longitude, latitude, height, and whatever else an app adds (a time).
        private mutating func position() -> Value? {
            var numbers = (0.0, 0.0, 0.0)
            var count = 0
            repeat {
                if peek() == UInt8(ascii: "n") {
                    // `null` stands for a height nobody knows.
                    guard count >= 2, word("null") != nil else { return nil }
                    continue
                }
                guard let value = number() else { return nil }
                switch count {
                case 0: numbers.0 = value
                case 1: numbers.1 = value
                case 2: numbers.2 = value
                default: break
                }
                count += 1
            } while skip(",")
            guard skip("]") else { return nil }
            return count < 2 ? .other : .position(numbers.0, numbers.1, count > 2 ? numbers.2 : nil)
        }

        private static func startsNumber(_ byte: UInt8) -> Bool {
            byte == UInt8(ascii: "-") || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
        }

        private mutating func number() -> Double? {
            guard let first = peek(), Self.startsNumber(first) else { return nil }
            let start = at
            while at < bytes.endIndex {
                let byte = bytes[at]
                guard Self.startsNumber(byte) || byte == UInt8(ascii: ".") || byte == UInt8(ascii: "+")
                    || byte | 32 == UInt8(ascii: "e") else { break }
                at += 1
            }
            return Double(String(decoding: bytes[start..<at], as: UTF8.self))
        }

        private mutating func word(_ word: String) -> Value? {
            guard bytes[at...].starts(with: word.utf8) else { return nil }
            at += word.utf8.count
            return .other
        }

        private mutating func string() -> String? {
            at += 1
            var out: [UInt8] = []
            var start = at
            while at < bytes.endIndex {
                let byte = bytes[at]
                if byte == UInt8(ascii: "\"") {
                    out += bytes[start..<at]
                    at += 1
                    return String(decoding: out, as: UTF8.self)
                }
                guard byte >= 32 else { return nil }
                if byte != UInt8(ascii: "\\") {
                    at += 1
                    continue
                }
                out += bytes[start..<at]
                guard at + 1 < bytes.endIndex else { return nil }
                let escape = bytes[at + 1]
                at += 2
                switch escape {
                case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): out.append(escape)
                case UInt8(ascii: "b"), UInt8(ascii: "f"), UInt8(ascii: "n"), UInt8(ascii: "r"), UInt8(ascii: "t"):
                    out.append(32)  // names are one line
                case UInt8(ascii: "u"):
                    guard let scalar = scalar() else { return nil }
                    out += String(scalar).utf8
                default: return nil
                }
                start = at
            }
            return nil
        }

        /// What follows `\u`: a sign, or the first half of one that takes a second `\u`.
        private mutating func scalar() -> Unicode.Scalar? {
            guard var code = hex() else { return nil }
            if (0xD800..<0xDC00).contains(code), bytes[at...].starts(with: "\\u".utf8) {
                at += 2
                guard let low = hex(), (0xDC00..<0xE000).contains(low) else { return nil }
                code = 0x10000 + (code - 0xD800) << 10 + (low - 0xDC00)
            }
            return Unicode.Scalar(code) ?? "\u{FFFD}"
        }

        private mutating func hex() -> UInt32? {
            guard at + 4 <= bytes.endIndex,
                  let code = UInt32(String(decoding: bytes[at..<(at + 4)], as: UTF8.self), radix: 16) else { return nil }
            at += 4
            return code
        }
    }
}
