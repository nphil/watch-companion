import Testing
@testable import GarminFiles
import WatchData

struct DecoderTests {
    /// A value of each type that is not its "no value" pattern.
    static func sample(_ type: BaseType) -> (bits: UInt64, expected: FitValue) {
        switch type {
        case .enumeration, .uint8, .uint8z, .byte: (200, .integer(200))
        case .int8: (0xF6, .integer(-10))
        case .int16: (0xFC18, .integer(-1000))
        case .uint16, .uint16z: (60000, .integer(60000))
        case .int32: (0xFFF0_BDC0, .integer(-1_000_000))
        case .uint32, .uint32z: (4_000_000_000, .integer(4_000_000_000))
        case .int64: (UInt64(bitPattern: -5_000_000_000), .integer(-5_000_000_000))
        case .uint64, .uint64z: (5_000_000_000, .number(5_000_000_000))
        case .float32: (UInt64(Float(1.5).bitPattern), .number(1.5))
        case .float64: (Double(-2.25).bitPattern, .number(-2.25))
        case .text: (UInt64(UInt8(ascii: "a")), .text("a"))
        }
    }

    @Test(arguments: BaseType.allCases, [false, true])
    func readsEveryTypeAndItsInvalidValue(type: BaseType, isBigEndian: Bool) throws {
        var writer = FitWriter()
        writer.isBigEndian = isBigEndian
        let (bits, expected) = Self.sample(type)
        writer.message(1000, [Field(0, type, [bits]), Field(1, type, [type.invalid])])
        let file = try FitFile(writer.file())
        #expect(file.integrity.isIntact)
        let message = try #require(file.messages.first)
        #expect(message.number == 1000)
        #expect(message.value(0) == expected)
        #expect(message.value(1) == nil)
        #expect(message.integer(1) == nil)
        #expect(message.number(1) == nil)
        #expect(message.value(2) == nil)
    }

    @Test(arguments: [12, 14])
    func readsBothHeaderSizes(headerSize: Int) throws {
        var writer = FitWriter()
        writer.message(1000, [.u8(0, 5)])
        let file = try FitFile(writer.file(headerSize: headerSize))
        #expect(file.integrity.isIntact)
        #expect(file.count == 1)
        #expect(file[0].integer(0) == 5)
    }

    @Test func readsArraysAndText() throws {
        var writer = FitWriter()
        writer.message(1000, [Field(0, .uint16, [1, 0xFFFF, 3]), .text(1, "Hike", size: 8), .text(2, "", size: 4)])
        let message = try FitFile(writer.file())[0]
        #expect(message.integers(0) == [1, nil, 3])
        #expect(message.integer(0, at: 2) == 3)
        #expect(message.integer(0, at: 3) == nil)
        #expect(message.value(0) == .list([.integer(1), nil, .integer(3)]))
        #expect(message.text(1) == "Hike")
        #expect(message.text(2) == nil)
        #expect(message.integer(1) == nil)
    }

    @Test func rebuildsCompressedTimestampsAcrossRollOver() throws {
        var writer = FitWriter()
        let start = testTime | 0x1F
        writer.message(1000, [.time(start)])
        writer.compressed(1001, [.u8(0, 1)], time: start)
        writer.compressed(1001, [.u8(0, 2)], time: start + 1)
        writer.compressed(1001, [.u8(0, 3)], time: start + 30)
        writer.compressed(1001, [.u8(0, 4)], time: start + 40)
        let file = try FitFile(writer.file())
        #expect(file.messages.map(\.timestamp) == [start, start, start + 1, start + 30, start + 40].map(UInt32.init))
    }

    @Test func compressedTimestampWithoutAnEarlierOneIsUnknown() throws {
        var writer = FitWriter()
        writer.compressed(1001, [.u8(0, 1)], time: 3)
        #expect(try FitFile(writer.file())[0].timestamp == nil)
    }

    @Test func skipsDeveloperFieldsAndKeepsThem() throws {
        var writer = FitWriter()
        writer.message(1000, [.u8(0, 1)], developer: [(number: 4, index: 0, bytes: [9, 8, 7])])
        writer.message(1000, [.u8(0, 2)], developer: [(number: 4, index: 0, bytes: [6, 5, 4])])
        let file = try FitFile(writer.file())
        #expect(file.messages.map { $0.integer(0) } == [1, 2])
        let field = try #require(file[1].developerFields.first)
        #expect(field.number == 4 && Array(field.bytes) == [6, 5, 4])
    }

    @Test func keepsUnknownMessagesByNumber() throws {
        var writer = FitWriter()
        writer.message(65_000, [.u32(9, 7)])
        writer.message(2, [.u8(0, 1)])
        writer.message(65_000, [.u32(9, 8)])
        let found = try FitFile(writer.file()).messages(numbered: 65_000)
        #expect(found.map { $0.integer(9) } == [7, 8])
        #expect(found[0].fieldNumbers == [9])
    }

    @Test func readsChainedFiles() throws {
        var first = FitWriter(), second = FitWriter()
        first.message(1000, [.u8(0, 1)])
        second.message(1001, [.u8(0, 2)])
        let file = try FitFile(first.file() + second.file(headerSize: 12))
        #expect(file.integrity.isIntact)
        #expect(file.messages.map(\.number) == [1000, 1001])
        #expect(file.checksums.count == 2)

        let trailing = try FitFile(first.file() + [1, 2, 3])
        #expect(trailing.integrity.trailingBytes == 3)
        #expect(trailing.count == 1)
    }

    @Test func returnsEverythingBeforeACut() throws {
        var writer = FitWriter()
        for i in 0..<5 { writer.message(1000, [.u32(0, i)]) }
        let whole = writer.file()
        // Header, one definition of 9 bytes, then 5 bytes per message.
        let firstMessage = 14 + 9
        for length in 14..<whole.count {
            let file = try FitFile(Array(whole.prefix(length)))
            #expect(file.integrity.isTruncated, "cut at \(length)")
            #expect(!file.integrity.checksumFailed)
            #expect(file.count == min(5, max(0, (length - firstMessage) / 5)), "cut at \(length)")
        }
    }

    @Test func reportsAWrongChecksum() throws {
        var writer = FitWriter()
        writer.message(1000, [.u8(0, 1)])
        var bytes = writer.file()
        bytes[bytes.count - 1] ^= 1
        let file = try FitFile(bytes)
        #expect(file.integrity.checksumFailed)
        #expect(!file.integrity.isTruncated && !file.integrity.isDamaged)
        #expect(file.count == 1)
    }

    @Test func reportsContentThatMakesNoSense() throws {
        var writer = FitWriter()
        writer.message(1000, [.u8(0, 1)])
        var bytes = writer.file()
        bytes[bytes.count - 4] = 0x05  // a data message of a kind that was never defined
        let file = try FitFile(bytes)
        #expect(file.integrity.isDamaged)
        #expect(file.integrity.checksumFailed)
    }

    @Test func refusesWhatIsNotAFile() {
        #expect(throws: FitFile.NotFit.self) { try FitFile([]) }
        #expect(throws: FitFile.NotFit.self) { try FitFile(Array(repeating: 0, count: 100)) }
        #expect(throws: FitFile.NotFit.self) { try GarminFile(Array("<?xml version='1.0'?>".utf8)) }
    }

    /// Damaged input must never trap: pure noise, noise behind a valid header, and real structures with flipped bytes.
    @Test func survivesRandomBytes() {
        var random = SeededGenerator(state: 42)
        var activity = writer(type: 4)
        for i in 0..<20 {
            activity.message(20, [.time(testTime + i), .i32(0, i), .u8(3, 100)])
            activity.message(55, [.u16(26, i), .u8(27, 60), .code(24, 6), .u32(3, i)], local: 1)
            activity.message(21, [.time(testTime + i), .code(0, 0), .code(1, i % 2)], local: 2)
            activity.message(1000, [.text(0, "x", size: 4)], local: 3, developer: [(number: 0, index: 0, bytes: [1])])
            activity.compressed(227, [.u32(1, testTime + i), .i16(0, 30), .i8(3, 50)], time: testTime + i)
        }
        let valid = activity.file()

        for round in 0..<3000 {
            var bytes: [UInt8]
            switch round % 3 {
            case 0:
                bytes = (0..<Int.random(in: 0..<300, using: &random)).map { _ in .random(in: 0...255, using: &random) }
            case 1:
                var noise = FitWriter().file()
                let length = Int.random(in: 0..<400, using: &random)
                noise.removeLast(2)
                noise[4] = UInt8(truncatingIfNeeded: length)
                noise[5] = UInt8(length >> 8)
                bytes = noise + (0..<length).map { _ in .random(in: 0...255, using: &random) }
            default:
                bytes = valid
                for _ in 0..<Int.random(in: 1...8, using: &random) {
                    bytes[Int.random(in: 0..<bytes.count, using: &random)] = .random(in: 0...255, using: &random)
                }
                if Bool.random(using: &random) {
                    bytes.removeLast(Int.random(in: 0..<bytes.count, using: &random))
                }
            }
            guard let file = try? FitFile(bytes) else { continue }
            for message in file.messages {
                for field in message.fieldNumbers {
                    _ = (message.value(field), message.integer(field), message.integers(field), message.text(field))
                }
                _ = message.developerFields.map { Array($0.bytes) }
            }
            let watch = GarminFile(file)
            _ = watch.monitoring?.increments
            if let track = watch.activity?.track {
                for i in 0..<track.count { _ = track[i] }
            }
        }
    }
}

struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ value >> 30) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ value >> 27) &* 0x94D0_49BB_1331_11EB
        return value ^ value >> 31
    }
}
