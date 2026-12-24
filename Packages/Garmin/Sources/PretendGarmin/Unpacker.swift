import GarminLink
import WatchLink

/// Unpacks what a phone packed (RFC 1950 to 1952), as far as tests need it: blocks as they are and blocks with a code of
/// their own, no repetitions. Strict: nil at the first thing that is not right.
package enum Unpacker {
    package static func unpack(_ packed: [UInt8], as packing: Packing) -> [UInt8]? {
        let (head, tail) = packing == .gzip ? (10, 8) : (2, 4)
        guard packed.count > head + tail else { return nil }
        switch packing {
        case .gzip: guard packed.starts(with: [0x1F, 0x8B, 8, 0]) else { return nil }
        case .zlib, .smallZlib: guard packed[0] & 15 == 8, (Int(packed[0]) << 8 | Int(packed[1])) % 31 == 0 else { return nil }
        }
        var bits = BitReader(packed[head..<(packed.count - tail)])
        guard let content = inflate(&bits), bits.isAtEnd else { return nil }
        let sums = packed.suffix(tail).map(UInt32.init)
        if packing == .gzip {
            let (check, size) = (sums[..<4].reversed().reduce(0) { $0 << 8 | $1 }, sums[4...].reversed().reduce(0) { $0 << 8 | $1 })
            return check == crc32(content) && size == UInt32(content.count) ? content : nil
        }
        return sums.reduce(0) { $0 << 8 | $1 } == adler32(content) ? content : nil
    }

    private static func inflate(_ bits: inout BitReader) -> [UInt8]? {
        var out: [UInt8] = []
        while true {
            guard let isLast = bits.number(1), let kind = bits.number(2) else { return nil }
            switch kind {
            case 0:
                bits.skipToByte()
                guard let size = bits.number(16), let check = bits.number(16), size ^ check == 0xFFFF,
                      let bytes = bits.bytes(size) else { return nil }
                out += bytes
            case 2:
                guard let code = letters(&bits) else { return nil }
                while true {
                    guard let letter = code.next(&bits), letter <= 256 else { return nil }
                    if letter == 256 { break }
                    out.append(UInt8(letter))
                }
            default: return nil
            }
            if isLast == 1 { return out }
        }
    }

    /// The code for letters that stands at the start of a block.
    private static func letters(_ bits: inout BitReader) -> Code? {
        guard let more = bits.number(5), let distances = bits.number(5), let count = bits.number(4) else { return nil }
        var sizes = [Int](repeating: 0, count: 19)
        for index in [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15].prefix(count + 4) {
            guard let size = bits.number(3) else { return nil }
            sizes[index] = size
        }
        guard let code = Code(sizes) else { return nil }
        var lengths: [Int] = []
        while lengths.count < more + distances + 258 {
            guard let symbol = code.next(&bits) else { return nil }
            switch symbol {
            case 0...15: lengths.append(symbol)
            case 16:
                guard let last = lengths.last, let times = bits.number(2) else { return nil }
                lengths += [Int](repeating: last, count: times + 3)
            case 17:
                guard let times = bits.number(3) else { return nil }
                lengths += [Int](repeating: 0, count: times + 3)
            default:
                guard let times = bits.number(7) else { return nil }
                lengths += [Int](repeating: 0, count: times + 11)
            }
        }
        guard lengths.count == more + distances + 258, Code(Array(lengths[(more + 257)...])) != nil else { return nil }
        return Code(Array(lengths[..<(more + 257)]))
    }

    private struct Code {
        private var symbols: [Int: Int] = [:]   // length << 16 | code

        /// Nil unless the code is complete, as unpackers demand.
        init?(_ lengths: [Int]) {
            var next = 0
            for length in 1...15 {
                next <<= 1
                for (symbol, _) in lengths.enumerated().filter({ $0.element == length }) {
                    symbols[length << 16 | next] = symbol
                    next += 1
                }
                guard next <= 1 << length else { return nil }
            }
            guard next == 1 << 15 else { return nil }
        }

        func next(_ bits: inout BitReader) -> Int? {
            var code = 0
            for length in 1...15 {
                guard let bit = bits.number(1) else { return nil }
                code = code << 1 | bit
                if let symbol = symbols[length << 16 | code] { return symbol }
            }
            return nil
        }
    }

    private struct BitReader {
        private let all: [UInt8]
        private var at = 0

        init(_ bytes: ArraySlice<UInt8>) { all = Array(bytes) }

        var isAtEnd: Bool { (at + 7) / 8 == all.count }

        mutating func number(_ count: Int) -> Int? {
            guard at + count <= all.count * 8 else { return nil }
            defer { at += count }
            var number = 0
            for index in 0..<count {
                let bit = all[(at + index) / 8] >> UInt8((at + index) % 8) & 1
                number |= Int(bit) << index
            }
            return number
        }

        mutating func skipToByte() { at = (at + 7) / 8 * 8 }

        mutating func bytes(_ count: Int) -> ArraySlice<UInt8>? {
            guard at / 8 + count <= all.count else { return nil }
            defer { at += count * 8 }
            return all[(at / 8)..<(at / 8 + count)]
        }
    }

    private static func adler32(_ content: [UInt8]) -> UInt32 {
        let (a, b) = content.reduce((1 as UInt32, 0 as UInt32)) { sums, byte in
            let a = (sums.0 + UInt32(byte)) % 65521
            return (a, (sums.1 + a) % 65521)
        }
        return b << 16 | a
    }

    private static func crc32(_ content: [UInt8]) -> UInt32 {
        ~content.reduce(~0) { crc, byte in
            (0..<8).reduce(crc ^ UInt32(byte)) { crc, _ in crc >> 1 ^ (crc & 1 == 1 ? 0xEDB8_8320 : 0) }
        }
    }
}
