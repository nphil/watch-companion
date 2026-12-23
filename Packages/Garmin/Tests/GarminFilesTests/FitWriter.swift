import GarminLink
@testable import GarminFiles
import WatchData

/// One field of a test message: its bit patterns, or its bytes for text.
struct Field {
    var number: UInt8
    var type: BaseType
    var values: [UInt64]

    init(_ number: UInt8, _ type: BaseType, _ values: [UInt64]) {
        self.number = number
        self.type = type
        self.values = values
    }

    private static func one(_ number: UInt8, _ type: BaseType, _ value: Int?) -> Field {
        Field(number, type, [value.map { UInt64(truncatingIfNeeded: $0) } ?? type.invalid])
    }

    static func code(_ number: UInt8, _ value: Int?) -> Field { one(number, .enumeration, value) }
    static func u8(_ number: UInt8, _ value: Int?) -> Field { one(number, .uint8, value) }
    static func i8(_ number: UInt8, _ value: Int?) -> Field { one(number, .int8, value) }
    static func u16(_ number: UInt8, _ value: Int?) -> Field { one(number, .uint16, value) }
    static func i16(_ number: UInt8, _ value: Int?) -> Field { one(number, .int16, value) }
    static func u32(_ number: UInt8, _ value: Int?) -> Field { one(number, .uint32, value) }
    static func i32(_ number: UInt8, _ value: Int?) -> Field { one(number, .int32, value) }
    static func u32z(_ number: UInt8, _ value: Int) -> Field { one(number, .uint32z, value) }
    static func time(_ value: Int) -> Field { u32(253, value) }
    static func text(_ number: UInt8, _ value: String, size: Int) -> Field {
        let bytes = Array(value.utf8) + Array(repeating: 0, count: size - value.utf8.count)
        return Field(number, .text, bytes.map(UInt64.init))
    }
}

/// Builds files the way the watch writes them, for tests.
struct FitWriter {
    var isBigEndian = false
    private(set) var body: [UInt8] = []
    private var layouts: [UInt8: [UInt8]] = [:]

    /// Writes a definition when the layout of `local` changes, then the data.
    mutating func message(_ number: UInt16, _ fields: [Field], local: UInt8 = 0,
                          developer: [(number: UInt8, index: UInt8, bytes: [UInt8])] = []) {
        define(number, fields, local: local, developer: developer.map { ($0.number, $0.index, $0.bytes.count) })
        body.append(local)
        appendData(fields)
        body += developer.flatMap(\.bytes)
    }

    /// A data message with a compressed timestamp header: its time is the low five bits of the header.
    mutating func compressed(_ number: UInt16, _ fields: [Field], local: UInt8 = 1, time: Int) {
        define(number, fields, local: local, developer: [])
        body.append(0x80 | local << 5 | UInt8(time & 0x1F))
        appendData(fields)
    }

    private mutating func define(_ number: UInt16, _ fields: [Field], local: UInt8, developer: [(UInt8, UInt8, Int)]) {
        var layout: [UInt8] = [0, isBigEndian ? 1 : 0]
        layout += bytes(UInt64(number), 2)
        layout.append(UInt8(fields.count))
        for field in fields {
            // Bit 7 marks types that depend on the byte order, as on the watch.
            let type = field.type.rawValue | (field.type.size > 1 ? 0x80 : 0)
            layout += [field.number, UInt8(field.values.count * field.type.size), type]
        }
        if !developer.isEmpty {
            layout.append(UInt8(developer.count))
            for (number, index, size) in developer { layout += [number, UInt8(size), index] }
        }
        guard layouts[local] != layout else { return }
        layouts[local] = layout
        body.append(0x40 | local | (developer.isEmpty ? 0 : 0x20))
        body += layout
    }

    private mutating func appendData(_ fields: [Field]) {
        for field in fields {
            for value in field.values { body += bytes(value, field.type.size) }
        }
    }

    private func bytes(_ value: UInt64, _ count: Int) -> [UInt8] {
        let little = (0..<count).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }
        return isBigEndian ? little.reversed() : little
    }

    func file(headerSize: Int = 14) -> [UInt8] {
        var out: [UInt8] = [UInt8(headerSize), 0x20, 0x08, 0x08]
        out += (0..<4).map { UInt8(truncatingIfNeeded: body.count >> (8 * $0)) }
        out += Array(".FIT".utf8)
        if headerSize == 14 {
            let crc = Checksum.of(out)
            out += [UInt8(truncatingIfNeeded: crc), UInt8(crc >> 8)]
        }
        out += body
        let crc = Checksum.of(out)
        return out + [UInt8(truncatingIfNeeded: crc), UInt8(crc >> 8)]
    }
}

/// 2025-12-22 10:00:00 UTC in the watch's seconds.
let testTime = 1_135_245_600

/// A file with its identification first, the way every file of the watch starts.
func writer(type: Int, created: Int = testTime) -> FitWriter {
    var writer = FitWriter()
    writer.message(0, [.code(0, type), .u16(1, 1), .u16(2, 4585), .u32z(3, 123), .u32(4, created), .u16(5, 7)])
    return writer
}
