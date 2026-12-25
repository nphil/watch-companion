import Foundation
import PretendZip
import Testing
import Zip

struct ZipTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "zip-\(UUID().uuidString)")

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    func open(_ bytes: [UInt8]) throws -> ZipReader {
        let url = folder.appending(path: "a.zip")
        try Data(bytes).write(to: url)
        return try ZipReader(contentsOf: url)
    }

    /// Long and uneven, so that unpacking takes several pieces.
    static let long: [UInt8] = (0..<900_000).map { UInt8(truncatingIfNeeded: ($0 &* 7) ^ ($0 >> 9)) }

    @Test func readsStoredAndPackedFilesAlsoWithZip64Fields() throws {
        for isZip64 in [false, true] {
            let zip = try open(PretendZip.archive([
                .init("a/stored", Array("hello".utf8), isDeflated: false),
                .init("a/packed", Self.long),
                .init("empty", []),
            ], isZip64: isZip64))
            #expect(!zip.isCut)
            #expect(zip.entries.map(\.name) == ["a/stored", "a/packed", "empty"])
            #expect(try zip.data(of: zip.entries[0], limit: 100) == Array("hello".utf8))
            #expect(try zip.data(of: zip.entries[1], limit: 1 << 20) == Self.long)
            #expect(try zip.start(of: zip.entries[1], count: 5) == Array(Self.long[0..<5]))
            #expect(try zip.data(of: zip.entries[2], limit: 1).isEmpty)
            #expect(try zip.stored(zip.entries[0]) != nil)
            #expect(try zip.stored(zip.entries[1]) == nil)
            #expect(throws: ZipError.tooLarge) { try zip.data(of: zip.entries[1], limit: 1000) }
            let out = folder.appending(path: "out")
            try zip.write(zip.entries[1], to: out, limit: 1 << 20)
            #expect([UInt8](try Data(contentsOf: out)) == Self.long)
        }
    }

    @Test func aDamagedFileFailsAloneAndACutArchiveSaysSo() throws {
        var bytes = PretendZip.archive([.init("one", Self.long), .init("two", Array(Self.long.reversed()))])
        bytes[200] ^= 0xFF
        let zip = try open(bytes)
        #expect(throws: ZipError.damaged) { try zip.data(of: zip.entries[0], limit: 1 << 20) }
        #expect(try zip.data(of: zip.entries[1], limit: 1 << 20) == Array(Self.long.reversed()))
        #expect(throws: ZipError.notAZip) { try open(Array(bytes[..<(bytes.count / 2)])) }
        #expect(throws: ZipError.notAZip) { try open([]) }
        #expect(throws: ZipError.notAZip) { try open(Array("not an archive at all".utf8)) }
    }

    /// A stored file that lies in the list but was cut out of the archive's middle.
    @Test func placesBeyondTheEndAreRefused() throws {
        var bytes = PretendZip.archive([.init("one", Self.long, isDeflated: false)])
        // The record's size in the list of contents, far too large.
        let list = bytes.count - 22 - 46 - 3
        bytes[list + 20] = 0xF0
        bytes[list + 23] = 0x7F
        bytes[list + 24] = 0xF0
        bytes[list + 27] = 0x7F
        let zip = try open(bytes)
        #expect(throws: ZipError.damaged) { try zip.data(of: zip.entries[0], limit: .max) }
    }

    @Test func aPlaceBeyondAnyFileIsDamageAndNoCrash() throws {
        var bytes = PretendZip.archive([.init("one", Array("abc".utf8))], isZip64: true)
        // The ZIP64 record before the locator (20 bytes) and the end record (22).
        let record = bytes.count - 22 - 20 - 56
        func put(_ value: Int, at: Int) {
            for i in 0..<8 { bytes[at + i] = UInt8(truncatingIfNeeded: value >> (8 * i)) }
        }
        // The file's place is the last thing in the list; the list's own place one less than it is, so that every
        // place is moved on by one.
        put(.max, at: record - 8)
        put(record - (46 + 3 + 28) - 1, at: record + 48)
        let zip = try open(bytes)
        #expect(throws: ZipError.damaged) { try zip.data(of: zip.entries[0], limit: 10) }
    }

    @Test func aListTooLargeToBeRealIsRefused() throws {
        let length = 33 << 20
        var bytes = [UInt8](repeating: 0, count: length)
        bytes += [0x50, 0x4B, 0x05, 0x06, 0, 0, 0, 0, 1, 0, 1, 0]
        bytes += (0..<4).map { UInt8(truncatingIfNeeded: length >> (8 * $0)) }
        bytes += [0, 0, 0, 0, 0, 0]
        #expect(throws: ZipError.damaged) { try open(bytes) }
    }

    @Test func whatIsWrittenIsReadAgain() throws {
        let url = folder.appending(path: "written.zip")
        var writer = try ZipWriter(url)
        try writer.add("one.fit", Data(Self.long))
        try writer.add("zwei-ü.fit", Data("x".utf8))
        try writer.finish()
        let zip = try ZipReader(contentsOf: url)
        #expect(zip.entries.map(\.name) == ["one.fit", "zwei-ü.fit"])
        #expect(try zip.data(of: zip.entries[0], limit: 1 << 20) == Self.long)
        #expect(try zip.data(of: zip.entries[1], limit: 10) == Array("x".utf8))
    }

    @Test func aCommentAndSomethingInFrontDoNotHideTheList() throws {
        var bytes = Array("garbage in front".utf8) + PretendZip.archive([.init("one", Array("abc".utf8))])
        bytes[bytes.count - 2] = 3
        bytes += Array("abc".utf8)
        let zip = try open(bytes)
        #expect(try zip.data(of: zip.entries[0], limit: 10) == Array("abc".utf8))
    }
}
