/// Unpacks a zlib or raw deflate stream (RFC 1950 and 1951), the way the pixels of a PNG and the files of a ZIP are
/// packed. The same code on every system, so that what the tests see is what the phone does.
public struct Inflate {
    /// Nil when it is damaged, or does not hold exactly `size` bytes.
    static func zlib(_ packed: [UInt8], size: Int) -> [UInt8]? {
        guard packed.count > 6, packed[0] & 15 == 8, (Int(packed[0]) << 8 | Int(packed[1])) % 31 == 0, packed[1] & 32 == 0
        else { return nil }
        var worker = Inflate(packed, from: 2, size: size)
        return worker.run() && worker.out.count == size ? worker.out : nil
    }

    /// A deflate stream without a header. Nil when it is damaged or cut off, or unpacks to more than `limit` bytes:
    /// unpacking stops there, whatever the file around it claims.
    public static func raw(_ packed: [UInt8], limit: Int) -> [UInt8]? {
        var worker = Inflate(packed, from: 0, size: limit)
        return worker.run() ? worker.out : nil
    }

    private static let lengthBase = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115,
                                     131, 163, 195, 227, 258]
    private static let lengthMore = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0]
    private static let distanceBase = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025,
                                       1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
    private static let distanceMore = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12,
                                       12, 13, 13]
    private static let order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]
    /// The code that needs no table in the stream.
    private static let plain = (letters: Code((0..<288).map { $0 < 144 ? 8 : $0 < 256 ? 9 : $0 < 280 ? 7 : 8 }),
                                distances: Code([Int](repeating: 5, count: 30)))

    private let packed: [UInt8]
    private var at: Int
    private var bits: UInt64 = 0
    private var held = 0
    /// Zeros were read after the end of the stream.
    private var isOver = false
    private var out: [UInt8] = []
    private let size: Int

    private init(_ packed: [UInt8], from start: Int, size: Int) {
        (self.packed, at, self.size) = (packed, start, size)
        out.reserveCapacity(size)
    }

    private mutating func run() -> Bool {
        var isLast = false, blocks = 0
        while !isLast {
            // Every block may bring its own tables: a stream of nothing but tiny blocks would take for ever.
            blocks += 1
            guard blocks <= 20_000 else { return false }
            isLast = take(1) == 1
            switch take(2) {
            case 0: guard copyPlain() else { return false }
            case 1: guard decode(Self.plain.letters, Self.plain.distances) else { return false }
            case 2:
                guard let (letters, distances) = codes(), decode(letters, distances) else { return false }
            default: return false
            }
            guard !isOver else { return false }
        }
        return true
    }

    private mutating func copyPlain() -> Bool {
        _ = take(held & 7)
        let (count, check) = (take(16), take(16))
        guard count ^ check == 0xFFFF, out.count + count <= size else { return false }
        for _ in 0..<count { out.append(UInt8(take(8))) }
        return !isOver
    }

    private mutating func decode(_ letters: Code, _ distances: Code) -> Bool {
        while !isOver {
            guard let symbol = next(letters) else { return false }
            if symbol < 256 {
                guard out.count < size else { return false }
                out.append(UInt8(symbol))
            } else if symbol == 256 {
                return true
            } else {
                guard symbol - 257 < Self.lengthBase.count else { return false }
                let length = Self.lengthBase[symbol - 257] + take(Self.lengthMore[symbol - 257])
                guard let far = next(distances), far < Self.distanceBase.count else { return false }
                let distance = Self.distanceBase[far] + take(Self.distanceMore[far])
                guard distance <= out.count, out.count + length <= size else { return false }
                for from in (out.count - distance)..<(out.count - distance + length) { out.append(out[from]) }
            }
        }
        return false
    }

    /// The two codes at the start of a block.
    private mutating func codes() -> (Code, Code)? {
        let (letters, distances, count) = (take(5) + 257, take(5) + 1, take(4) + 4)
        var sizes = [Int](repeating: 0, count: 19)
        for index in Self.order.prefix(count) { sizes[index] = take(3) }
        let code = Code(sizes)
        var lengths: [Int] = []
        while lengths.count < letters + distances {
            guard !isOver, let symbol = next(code) else { return nil }
            switch symbol {
            case 0...15: lengths.append(symbol)
            case 16:
                guard let last = lengths.last else { return nil }
                lengths += [Int](repeating: last, count: take(2) + 3)
            case 17: lengths += [Int](repeating: 0, count: take(3) + 3)
            default: lengths += [Int](repeating: 0, count: take(7) + 11)
            }
        }
        guard lengths.count == letters + distances else { return nil }
        return (Code(Array(lengths[..<letters])), Code(Array(lengths[letters...])))
    }

    private mutating func fill() {
        while held <= 48 {
            guard at < packed.count else { return }
            bits |= UInt64(packed[at]) << UInt64(held)
            at += 1
            held += 8
        }
    }

    private mutating func take(_ count: Int) -> Int {
        if held < count { fill() }
        guard held >= count else {
            isOver = true
            return 0
        }
        defer {
            bits >>= UInt64(count)
            held -= count
        }
        return Int(bits & (1 << UInt64(count) - 1))
    }

    private mutating func next(_ code: Code) -> Int? {
        if held < 15 { fill() }
        let entry = code.table[Int(bits & 0x7FFF)]
        let length = Int(entry & 15)
        guard length > 0, length <= held else { return nil }
        bits >>= UInt64(length)
        held -= length
        return Int(entry >> 4)
    }

    /// For any 15 bits that may come next: the symbol they start with, and its length in the lowest four bits.
    private struct Code {
        private(set) var table = [UInt16](repeating: 0, count: 1 << 15)

        init(_ lengths: [Int]) {
            var code = 0
            for length in 1...15 {
                for symbol in lengths.indices where lengths[symbol] == length {
                    guard code < 1 << length else { return }  // more symbols than such a code can have
                    var turned = 0
                    for bit in 0..<length where code >> bit & 1 == 1 { turned |= 1 << (length - 1 - bit) }
                    for index in stride(from: turned, to: table.count, by: 1 << length) {
                        table[index] = UInt16(symbol << 4 | length)
                    }
                    code += 1
                }
                code <<= 1
            }
        }
    }
}
