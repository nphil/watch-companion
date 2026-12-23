/// The watch's structured messages (protocol buffers) without a schema: numbered fields holding a number or bytes.
package struct Fields: Equatable, Sendable {
    package enum Value: Equatable, Sendable {
        case number(UInt64)
        /// Four bytes, which hold a number or a float.
        case fixed32(UInt32)
        case bytes(ArraySlice<UInt8>)
    }

    package private(set) var all: [(number: Int, value: Value)] = []

    package init() {}

    package static func == (a: Fields, b: Fields) -> Bool { a.bytes == b.bytes }

    // MARK: Reading

    /// Nil when the bytes are not a well-formed message.
    package init?(_ bytes: ArraySlice<UInt8>) {
        var reader = ByteReader(bytes)
        do throws(ByteReader.Truncated) {
            while reader.remaining > 0 {
                let key = try Self.varint(&reader)
                guard key >> 3 > 0, key >> 3 <= 0x1FFF_FFFF else { return nil }
                let value: Value
                switch key & 7 {
                case 0: value = .number(try Self.varint(&reader))
                case 1: value = .number(try reader.read(UInt64.self))
                case 2:
                    guard let size = Int(exactly: try Self.varint(&reader)) else { return nil }
                    value = .bytes(try reader.take(size))
                case 5: value = .fixed32(try reader.read(UInt32.self))
                default: return nil
                }
                all.append((Int(key >> 3), value))
            }
        } catch {
            return nil
        }
    }

    package subscript(_ number: Int) -> Fields? {
        guard case .bytes(let bytes)? = value(number) else { return nil }
        return Fields(bytes)
    }

    /// Every message under this number, in order.
    package func list(_ number: Int) -> [Fields] {
        all.compactMap { field in
            if field.number == number, case .bytes(let bytes) = field.value { Fields(bytes) } else { nil }
        }
    }

    package func number(_ number: Int) -> UInt64? {
        switch value(number) {
        case .number(let value): value
        case .fixed32(let value): UInt64(value)
        default: nil
        }
    }

    /// A number with its sign.
    package func integer(_ number: Int) -> Int? {
        self.number(number).map { Int(truncatingIfNeeded: $0) }
    }

    /// A float, or a whole number sent as one.
    package func float(_ number: Int) -> Double? {
        switch value(number) {
        case .number(let value): Double(Int64(bitPattern: value))
        case .fixed32(let value): Double(Float(bitPattern: value))
        default: nil
        }
    }

    package func data(_ number: Int) -> [UInt8]? {
        guard case .bytes(let bytes)? = value(number) else { return nil }
        return Array(bytes)
    }

    package func text(_ number: Int) -> String? {
        guard case .bytes(let bytes)? = value(number) else { return nil }
        return String(decoding: bytes, as: UTF8.self)
    }

    package func has(_ number: Int) -> Bool { value(number) != nil }

    private func value(_ number: Int) -> Value? { all.last { $0.number == number }?.value }

    private static func varint(_ reader: inout ByteReader) throws(ByteReader.Truncated) -> UInt64 {
        var value: UInt64 = 0
        for shift in stride(from: 0, to: 70, by: 7) {
            let byte = try reader.read(UInt8.self)
            value |= UInt64(byte & 0x7F) << shift
            if byte < 0x80 { return value }
        }
        throw ByteReader.Truncated()
    }

    // MARK: Writing

    package func with(_ number: Int, _ value: UInt64) -> Fields { adding(number, .number(value)) }
    package func with(_ number: Int, _ text: String) -> Fields { adding(number, .bytes(Array(text.utf8)[...])) }
    package func with(_ number: Int, _ fields: Fields) -> Fields { adding(number, .bytes(fields.bytes[...])) }
    package func with(_ number: Int, float: Float) -> Fields { adding(number, .fixed32(float.bitPattern)) }
    package func with(_ number: Int, data: [UInt8]) -> Fields { adding(number, .bytes(data[...])) }

    private func adding(_ number: Int, _ value: Value) -> Fields {
        var copy = self
        copy.all.append((number, value))
        return copy
    }

    package var bytes: [UInt8] {
        var out: [UInt8] = []
        for (number, value) in all {
            switch value {
            case .number(let value):
                Self.append(UInt64(number) << 3, to: &out)
                Self.append(value, to: &out)
            case .fixed32(let value):
                Self.append(UInt64(number) << 3 | 5, to: &out)
                out.append(little: value)
            case .bytes(let bytes):
                Self.append(UInt64(number) << 3 | 2, to: &out)
                Self.append(UInt64(bytes.count), to: &out)
                out += bytes
            }
        }
        return out
    }

    private static func append(_ value: UInt64, to out: inout [UInt8]) {
        var value = value
        while value >= 0x80 {
            out.append(UInt8(truncatingIfNeeded: value) | 0x80)
            value >>= 7
        }
        out.append(UInt8(value))
    }
}
