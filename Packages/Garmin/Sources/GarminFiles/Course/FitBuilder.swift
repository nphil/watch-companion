import GarminLink

/// Writes the messages of one FIT file. Each message number gets a layout of its own, written before its first use.
struct FitBuilder {
    /// One field: its number, its type as a definition names it, and its bytes.
    struct Value {
        var number, type: UInt8
        var bytes: [UInt8]

        private static func whole(_ number: UInt8, _ type: BaseType, _ value: Int?, most: UInt64) -> Value {
            let bits = value.map { min(UInt64(max(0, $0)), most) } ?? type.invalid
            // Bit 7 marks the types whose bytes have an order.
            return Value(number: number, type: type.rawValue | (type.size > 1 ? 0x80 : 0),
                         bytes: (0..<type.size).map { UInt8(truncatingIfNeeded: bits >> (8 * $0)) })
        }

        static func enumeration(_ number: UInt8, _ value: Int) -> Value { whole(number, .enumeration, value, most: 0xFE) }
        static func uint8(_ number: UInt8, _ value: Int) -> Value { whole(number, .uint8, value, most: 0xFE) }
        static func uint16(_ number: UInt8, _ value: Int?) -> Value { whole(number, .uint16, value, most: 0xFFFE) }
        static func uint32(_ number: UInt8, _ value: Int) -> Value { whole(number, .uint32, value, most: 0xFFFF_FFFE) }
        static func uint32z(_ number: UInt8, _ value: Int) -> Value { whole(number, .uint32z, value, most: 0xFFFF_FFFF) }

        /// A latitude or longitude: the circle cut into 2^32 parts.
        static func degrees(_ number: UInt8, _ degrees: Double?) -> Value {
            let parts = degrees.map { Int32(clamping: Int(($0 * (2_147_483_648 / 180)).rounded())) } ?? .max
            let bits = UInt32(bitPattern: parts)
            return Value(number: number, type: BaseType.int32.rawValue | 0x80,
                         bytes: (0..<4).map { UInt8(truncatingIfNeeded: bits >> (8 * $0)) })
        }

        /// `size` bytes, the text and zeros. The text is shorter than that.
        static func text(_ number: UInt8, _ text: String, size: Int) -> Value {
            var bytes = Array(text.utf8.prefix(size - 1))
            bytes += repeatElement(0, count: size - bytes.count)
            return Value(number: number, type: BaseType.text.rawValue, bytes: bytes)
        }
    }

    private var body: [UInt8] = []
    /// The message numbers that have a layout, by their place.
    private var layouts: [UInt16] = []

    /// Every message of a number holds the same fields, in the same sizes.
    mutating func message(_ number: UInt16, _ values: [Value]) {
        let local: UInt8
        if let known = layouts.firstIndex(of: number) {
            local = UInt8(known)
        } else {
            local = UInt8(layouts.count)
            layouts.append(number)
            body += [0x40 | local, 0, 0]  // little-endian
            body.append(little: number)
            body.append(UInt8(values.count))
            for value in values { body += [value.number, UInt8(value.bytes.count), value.type] }
        }
        body.append(local)
        for value in values { body += value.bytes }
    }

    func file() -> [UInt8] {
        var out: [UInt8] = [14, 0x10]  // header size, protocol 1.0
        out.reserveCapacity(body.count + 16)
        out.append(little: UInt16(2132))  // profile version
        out.append(little: UInt32(body.count))
        out += Array(".FIT".utf8)
        out.append(little: Checksum.of(out))
        out += body
        out.append(little: Checksum.of(out))
        return out
    }
}
