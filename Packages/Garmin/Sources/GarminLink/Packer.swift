import WatchLink

/// Packs the content of an answer for the way (deflate, RFC 1951, in one of its wrappers). Nearly all of it is Base64: 64
/// letters of eight bits each. Here they take six, as many as the bytes behind them need. It does not look for
/// repetitions: map pieces have hardly any, and so it takes no time.
enum Packer {
    static func pack(_ content: [UInt8], as packing: Packing) -> [UInt8] {
        let body = deflate(content)
        return switch packing {
        case .zlib: [0x78, 0x9C] + body + adler32(content).bigEndianBytes
        case .smallZlib: [0x28, 0x15] + body + adler32(content).bigEndianBytes
        case .gzip:
            [0x1F, 0x8B, 8, 0, 0, 0, 0, 0, 0, 0xFF] + body + crc32(content).bigEndianBytes.reversed()
                + UInt32(truncatingIfNeeded: content.count).bigEndianBytes.reversed()
        }
    }

    /// The longest stretch of Base64 packed, the few bytes around it as they are.
    private static func deflate(_ content: [UInt8]) -> [UInt8] {
        var stretch = 0..<0, start = 0
        for end in 0...content.count where end == content.count || letters[Int(content[end])].count == 0 {
            if end - start > stretch.count { stretch = start..<end }
            start = end + 1
        }
        // What describes the code takes some 30 bytes.
        if stretch.count < 200 { stretch = content.count..<content.count }
        var out = BitWriter()
        out.plain(content[..<stretch.lowerBound], isLast: stretch.isEmpty)
        if !stretch.isEmpty {
            out.put(0b100, 3)  // not the last block, a code of its own
            out.put(0, 5)      // 257 letters
            out.put(1, 5)      // 2 distances, not used: some unpackers want to see two
            out.put(14, 4)     // 18 lengths of the code that describes the code, in the standard's order
            for count in [2, 2, 4, 0, 4, 4, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4] { out.put(count, 3) }
            for (symbol, extra) in description {
                out.code(symbol.code, symbol.count)
                if let extra { out.put(extra.value, extra.bits) }
            }
            for byte in content[stretch] { out.code(letters[Int(byte)].code, letters[Int(byte)].count) }
            out.code(end.code, end.count)
            out.plain(content[stretch.upperBound...], isLast: true)
        }
        return out.bytes
    }

    private typealias Symbol = (code: Int, count: Int)

    /// 63 letters take six bits, `/` and `=` eight, the end seven: together exactly a complete code.
    private static let letters: [Symbol] = {
        var letters = [Symbol](repeating: (0, 0), count: 256)
        let short = [UInt8(ascii: "+")] + (UInt8(ascii: "0")...UInt8(ascii: "9")) + (UInt8(ascii: "A")...UInt8(ascii: "Z"))
            + (UInt8(ascii: "a")...UInt8(ascii: "z"))
        for (code, byte) in short.enumerated() { letters[Int(byte)] = (code, 6) }
        letters[Int(UInt8(ascii: "/"))] = (254, 8)
        letters[Int(UInt8(ascii: "="))] = (255, 8)
        return letters
    }()
    private static let end: Symbol = (126, 7)

    /// The lengths of all these codes in order, shortened: letters of the code that describes it, some with extra bits.
    private static let description: [(Symbol, (value: Int, bits: Int)?)] = {
        let one: Symbol = (0b1100, 4), six: Symbol = (0b00, 2), seven: Symbol = (0b1101, 4), eight: Symbol = (0b1110, 4)
        /// The length before 3 to 6 times again, 3 to 10 and 11 to 138 unused letters
        func again(_ times: Int) -> (Symbol, (value: Int, bits: Int)?) { ((0b01, 2), (times - 3, 2)) }
        func few(_ times: Int) -> (Symbol, (value: Int, bits: Int)?) { ((0b10, 2), (times - 3, 3)) }
        func many(_ times: Int) -> (Symbol, (value: Int, bits: Int)?) { ((0b1111, 4), (times - 11, 7)) }
        let alphabet = [(six, nil), again(6), again(6), again(6), again(6), (six, nil)]
        return [many(43), (six, nil), few(3), (eight, nil), (six, nil), again(6), again(3), few(3), (eight, nil), few(3)]
            + alphabet + [few(6)] + alphabet + [many(133), (seven, nil), (one, nil), (one, nil)]
    }()

    private struct BitWriter {
        private(set) var bytes: [UInt8] = []
        private var last: UInt32 = 0, used = 0

        /// Lowest bit first
        mutating func put(_ value: Int, _ count: Int) {
            last |= UInt32(value) << used
            used += count
            while used >= 8 {
                bytes.append(UInt8(truncatingIfNeeded: last))
                last >>= 8
                used -= 8
            }
        }

        /// A letter's code: highest bit first
        mutating func code(_ code: Int, _ count: Int) {
            put((0..<count).reduce(0) { $0 | (code >> $1 & 1) << (count - 1 - $1) }, count)
        }

        /// Bytes as they are, at most 65535 to a block
        mutating func plain(_ content: ArraySlice<UInt8>, isLast: Bool) {
            var rest = content
            repeat {
                let block = rest.prefix(0xFFFF)
                rest = rest.dropFirst(0xFFFF)
                put(isLast && rest.isEmpty ? 1 : 0, 3)
                if used > 0 { put(0, 8 - used) }
                let size = UInt16(block.count)
                for number in [size, ~size] { bytes += [UInt8(truncatingIfNeeded: number), UInt8(number >> 8)] }
                bytes += block
            } while !rest.isEmpty
        }
    }

    private static func adler32(_ content: [UInt8]) -> UInt32 {
        var (a, b) = (1 as UInt32, 0 as UInt32)
        for byte in content {
            a = (a + UInt32(byte)) % 65521
            b = (b + a) % 65521
        }
        return b << 16 | a
    }

    private static func crc32(_ content: [UInt8]) -> UInt32 {
        ~content.reduce(~0) { crc, byte in
            (0..<8).reduce(crc ^ UInt32(byte)) { crc, _ in crc >> 1 ^ (crc & 1 == 1 ? 0xEDB8_8320 : 0) }
        }
    }
}

private extension UInt32 {
    var bigEndianBytes: [UInt8] { [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: self >> $0) } }
}
