/// One tile of a vector map (version 2 of the open specification, github.com/mapbox/vector-tile-spec), as far as someone
/// wants to know: a whole one holds every name in sixty languages.
package struct VectorTile {
    package struct Feature {
        package enum Shape {
            case places([Point])
            /// Areas come as their outlines, closed, with those of the holes in them.
            case lines([[Point]])
        }

        fileprivate(set) var values: [String: Value] = [:]
        package var shape: Shape

        /// The value as text; nil when there is none.
        package subscript(key: String) -> String? {
            switch values[key] {
            case .text(let text)?: text.isEmpty ? nil : text
            case .number(let number)?: Int(exactly: number).map { "\($0)" } ?? "\(number)"
            case nil: nil
            }
        }

        func number(_ key: String) -> Double? {
            switch values[key] {
            case .number(let number)?: number
            case .text(let text)?: Double(text)
            case nil: nil
            }
        }
    }

    enum Value {
        case text(String), number(Double)
    }

    private var layers: [String: [Feature]] = [:]

    package subscript(layer: String) -> [Feature] { layers[layer] ?? [] }

    /// `wanted`: the values of each layer. Places come in units of `edge` per tile. Nil when the bytes are damaged.
    package init?(_ bytes: [UInt8], wanted: [String: Set<String>], edge: Double) {
        var reader = Reader(bytes: bytes, at: 0, end: bytes.count)
        while !reader.isAtEnd {
            guard let field = reader.field() else { return nil }
            guard field.number == 3, field.kind == 2 else {
                guard reader.skip(field.kind) else { return nil }
                continue
            }
            guard let layer = reader.part(), read(layer, wanted, edge) else { return nil }
        }
    }

    private mutating func read(_ layer: Reader, _ wanted: [String: Set<String>], _ edge: Double) -> Bool {
        // The name may stand anywhere, so the first round only looks for it and for the lists.
        var (reader, name, extent) = (layer, "", 4096.0), keys: [String] = [], values: [Value] = [], features: [Reader] = []
        while !reader.isAtEnd {
            guard let field = reader.field() else { return false }
            switch (field.number, field.kind) {
            case (1, 2): guard let text = reader.text() else { return false }; name = text
            case (2, 2): guard let part = reader.part() else { return false }; features.append(part)
            case (3, 2): guard let text = reader.text() else { return false }; keys.append(text)
            case (4, 2): guard let part = reader.part(), let value = Self.value(part) else { return false }; values.append(value)
            case (5, 0): guard let number = reader.varint() else { return false }; extent = Double(number)
            default: guard reader.skip(field.kind) else { return false }
            }
        }
        guard let wantedKeys = wanted[name] else { return true }
        guard extent > 0 else { return false }
        let isWanted = keys.map(wantedKeys.contains)
        for part in features {
            var (reader, kind) = (part, 0 as UInt64), pairs: Reader?, geometry: Reader?
            while !reader.isAtEnd {
                guard let field = reader.field() else { return false }
                switch (field.number, field.kind) {
                case (2, 2): pairs = reader.part()
                case (3, 0): kind = reader.varint() ?? 0
                case (4, 2): geometry = reader.part()
                default: guard reader.skip(field.kind) else { return false }
                }
            }
            guard var geometry, let parts = Self.parts(&geometry, edge / extent, edge) else { return false }
            guard (1...3).contains(kind) else { continue }
            var feature = Feature(shape: kind == 1 ? .places(parts.flatMap(\.self)) : .lines(parts))
            while var rest = pairs, !rest.isAtEnd {
                guard let key = rest.varint(), let value = rest.varint(), key < keys.count, value < values.count
                else { return false }
                if isWanted[Int(key)] { feature.values[keys[Int(key)]] = values[Int(value)] }
                pairs = rest
            }
            layers[name, default: []].append(feature)
        }
        return true
    }

    private static func value(_ part: Reader) -> Value? {
        var reader = part, value = Value.text("")
        while !reader.isAtEnd {
            guard let field = reader.field() else { return nil }
            switch (field.number, field.kind) {
            case (1, 2): guard let text = reader.text() else { return nil }; value = .text(text)
            case (2, 5): guard let bits = reader.fixed(4) else { return nil }; value = .number(Double(Float(bitPattern: UInt32(bits))))
            case (3, 1): guard let bits = reader.fixed(8) else { return nil }; value = .number(Double(bitPattern: bits))
            case (4, 0): guard let bits = reader.varint() else { return nil }; value = .number(Double(Int64(bitPattern: bits)))
            case (5, 0), (7, 0): guard let bits = reader.varint() else { return nil }; value = .number(Double(bits))
            case (6, 0): guard let bits = reader.varint() else { return nil }; value = .number(Double(Reader.signed(bits)))
            default: guard reader.skip(field.kind) else { return nil }
            }
        }
        return value
    }

    /// Follows the commands of a geometry: go somewhere, draw on from there, close the ring.
    private static func parts(_ reader: inout Reader, _ scale: Double, _ edge: Double) -> [[Point]]? {
        var (x, y) = (0 as Int64, 0 as Int64), parts: [[Point]] = []
        while !reader.isAtEnd {
            guard let command = reader.varint() else { return nil }
            switch command & 7 {
            case 7:
                guard let first = parts.last?.first else { return nil }
                parts[parts.count - 1].append(first)
            case let what where what == 1 || what == 2:
                guard what == 1 || !parts.isEmpty, command >> 3 <= UInt64(reader.end - reader.at) else { return nil }
                for _ in 0..<command >> 3 {
                    guard let dx = reader.varint(), let dy = reader.varint() else { return nil }
                    x &+= Reader.signed(dx)
                    y &+= Reader.signed(dy)
                    if what == 1 { parts.append([]) }
                    let point = Point(Double(x), Double(y)) * scale
                    // Tiles show a little of their neighbours, but not the other side of the world.
                    guard max(abs(point.x), abs(point.y)) < 16 * edge else { return nil }
                    parts[parts.count - 1].append(point)
                }
            default: return nil
            }
        }
        return parts
    }

    /// Reads what Protocol Buffers wrote.
    private struct Reader {
        let bytes: [UInt8]
        var at: Int
        let end: Int

        var isAtEnd: Bool { at >= end }

        static func signed(_ bits: UInt64) -> Int64 { Int64(bitPattern: bits >> 1) ^ -Int64(bitPattern: bits & 1) }

        mutating func varint() -> UInt64? {
            var number: UInt64 = 0
            for shift in stride(from: 0 as UInt64, to: 64, by: 7) {
                guard at < end else { return nil }
                let byte = bytes[at]
                at += 1
                number |= UInt64(byte & 0x7F) << shift
                if byte < 0x80 { return number }
            }
            return nil
        }

        mutating func field() -> (number: Int, kind: Int)? { varint().map { (Int(truncatingIfNeeded: $0 >> 3), Int($0 & 7)) } }

        mutating func part() -> Reader? {
            guard let size = varint(), size <= UInt64(end - at) else { return nil }
            defer { at += Int(size) }
            return Reader(bytes: bytes, at: at, end: at + Int(size))
        }

        mutating func text() -> String? { part().map { String(decoding: bytes[$0.at..<$0.end], as: UTF8.self) } }

        mutating func fixed(_ count: Int) -> UInt64? {
            guard at + count <= end else { return nil }
            defer { at += count }
            return (0..<count).reduce(0) { $0 | UInt64(bytes[at + $1]) << UInt64($1 * 8) }
        }

        mutating func skip(_ kind: Int) -> Bool {
            switch kind {
            case 0: varint() != nil
            case 1: fixed(8) != nil
            case 2: part() != nil
            case 5: fixed(4) != nil
            default: false
            }
        }
    }
}
