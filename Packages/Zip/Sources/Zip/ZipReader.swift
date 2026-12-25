import Foundation
#if canImport(Darwin)
import zlib
#else
import CZlib
#endif

/// One file of an archive, as its list of contents names it.
public struct ZipEntry: Sendable {
    /// As spelled in the archive. Never a place to write to.
    public let name: String
    /// Unpacked and as stored.
    public let size: Int
    public let packed: Int
    /// When it was last changed, in the archive's own reckoning: larger is later.
    public let modified: UInt32
    /// Where its record starts, counted from the archive's start.
    let header: Int
    let method: Int
    let checksum: UInt32
    let flags: Int

    public var isFolder: Bool { name.hasSuffix("/") }
}

/// A ZIP read from its list of contents at the end, with ZIP64.
public struct ZipReader: Sendable {
    public let entries: [ZipEntry]
    /// The list of contents ends early or holds a record that cannot be read: some files are unknown.
    public let isCut: Bool
    private let source: FileSlice
    /// How far what the archive says about places is off, for one with something before its start.
    private let shift: Int

    /// Larger lists are not real: this one holds some 500,000 files.
    private static let directoryLimit = 32 << 20
    static let chunk = 256 << 10

    public init(contentsOf url: URL) throws {
        try self.init(FileSlice(contentsOf: url))
    }

    public init(_ source: FileSlice) throws {
        self.source = source
        let (offset, length, count, end) = try Self.directory(of: source)
        shift = end - length - offset
        guard length <= Self.directoryLimit, offset + shift >= 0 else { throw ZipError.damaged }
        let list = try source.bytes(at: offset + shift, count: length)
        var entries: [ZipEntry] = []
        entries.reserveCapacity(min(count, length / 46))
        var at = 0, isCut = false
        while at < length {
            guard let entry = Self.entry(list, at: &at) else {
                isCut = true
                break
            }
            entries.append(entry)
        }
        self.entries = entries
        self.isCut = isCut || entries.count < count
    }

    // MARK: Reading

    /// The first bytes of a file, to tell what it is. Its checksum is not looked at.
    public func start(of entry: ZipEntry, count: Int) throws -> [UInt8] {
        let wanted = min(count, entry.size)
        var result: [UInt8] = []
        result.reserveCapacity(wanted)
        try unpack(entry, checked: false) { piece in
            result.append(contentsOf: piece.prefix(wanted - result.count))
            return result.count < wanted
        }
        guard result.count == wanted else { throw ZipError.damaged }
        return result
    }

    /// A whole file of at most `limit` bytes.
    public func data(of entry: ZipEntry, limit: Int) throws -> [UInt8] {
        guard entry.size <= limit else { throw ZipError.tooLarge }
        var result: [UInt8] = []
        result.reserveCapacity(entry.size)
        try unpack(entry, checked: true) { piece in
            result.append(contentsOf: piece)
            return true
        }
        return result
    }

    /// Unpacks a file of at most `limit` bytes to a place of the caller's choosing, never one the archive names.
    public func write(_ entry: ZipEntry, to url: URL, limit: Int) throws {
        guard entry.size <= limit else { throw ZipError.tooLarge }
        guard FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try unpack(entry, checked: true) { piece in
            try Task.checkCancellation()
            try handle.write(contentsOf: piece)
            return true
        }
    }

    /// The file where it lies, when it is stored as it is: an archive inside an archive then needs no copy.
    public func stored(_ entry: ZipEntry) throws -> FileSlice? {
        guard entry.method == 0, entry.flags & 1 == 0, entry.size == entry.packed else { return nil }
        return try body(of: entry)
    }

    private func body(of entry: ZipEntry) throws -> FileSlice {
        // The archive may name any place at all: nothing is added to it before it is known to be in the file.
        let (place, isOver) = entry.header.addingReportingOverflow(shift)
        guard !isOver, place >= 0, place <= source.count else { throw ZipError.damaged }
        let header = try source.bytes(at: place, count: 30)
        guard Self.number(header, 0, 4) == 0x0403_4B50 else { throw ZipError.damaged }
        let extra = Self.number(header, 26, 2) + Self.number(header, 28, 2)
        return try source.slice(at: place + 30 + extra, count: entry.packed)
    }

    /// Hands the file on piece by piece until `take` has enough. `checked`: it must be as long and have the checksum
    /// the list says.
    private func unpack(_ entry: ZipEntry, checked: Bool,
                        _ take: (UnsafeBufferPointer<UInt8>) throws -> Bool) throws {
        // The lowest flag: encrypted.
        guard entry.flags & 1 == 0, entry.method == 0 || entry.method == 8 else { throw ZipError.unsupported }
        let body = try body(of: entry)
        var checksum = crc32(0, nil, 0)
        var length = 0
        func hand(_ piece: UnsafeBufferPointer<UInt8>) throws -> Bool {
            length += piece.count
            // What unpacks to more than it says stops here, however much that would be.
            guard length <= entry.size else { throw ZipError.damaged }
            if checked { checksum = crc32(checksum, piece.baseAddress, uInt(piece.count)) }
            return try take(piece)
        }
        let finished = entry.method == 0 ? try Self.copy(body, hand) : try Self.inflate(body, hand)
        if checked, finished, length != entry.size || UInt32(truncatingIfNeeded: checksum) != entry.checksum {
            throw ZipError.damaged
        }
    }

    /// False when `take` had enough before the end.
    private static func copy(_ source: FileSlice, _ take: (UnsafeBufferPointer<UInt8>) throws -> Bool) throws -> Bool {
        let buffer = UnsafeMutableRawBufferPointer.allocate(byteCount: chunk, alignment: 1)
        defer { buffer.deallocate() }
        var at = 0
        while at < source.count {
            let part = UnsafeMutableRawBufferPointer(rebasing: buffer[0..<min(chunk, source.count - at)])
            try source.read(into: part, at: at)
            at += part.count
            let bytes = UnsafeBufferPointer(part.bindMemory(to: UInt8.self))
            guard try take(bytes) else { return false }
        }
        return true
    }

    private static func inflate(_ source: FileSlice,
                                _ take: (UnsafeBufferPointer<UInt8>) throws -> Bool) throws -> Bool {
        var stream = z_stream()
        // Negative bits: a deflate stream without a header.
        guard inflateInit2_(&stream, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw ZipError.damaged
        }
        defer { inflateEnd(&stream) }
        let input = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
        let output = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
        defer {
            input.deallocate()
            output.deallocate()
        }
        var at = 0
        while true {
            if stream.avail_in == 0 {
                let count = min(chunk, source.count - at)
                if count > 0 {
                    try source.read(into: UnsafeMutableRawBufferPointer(start: input, count: count), at: at)
                    at += count
                    stream.next_in = input
                    stream.avail_in = uInt(count)
                }
            }
            stream.next_out = output
            stream.avail_out = uInt(chunk)
            let status = zlib_inflate(&stream)
            guard status == Z_OK || status == Z_STREAM_END else { throw ZipError.damaged }
            let produced = chunk - Int(stream.avail_out)
            if produced > 0, !(try take(UnsafeBufferPointer(start: output, count: produced))) { return false }
            if status == Z_STREAM_END { return true }
            // Cut off: nothing left to read and the stream is not at its end.
            guard produced > 0 || stream.avail_in > 0 || at < source.count else { throw ZipError.damaged }
        }
    }

    // MARK: The list of contents

    private static func number(_ bytes: [UInt8], _ at: Int, _ size: Int) -> Int {
        var value: UInt64 = 0
        for i in stride(from: at + size - 1, through: at, by: -1) { value = value << 8 | UInt64(bytes[i]) }
        return Int(truncatingIfNeeded: value)
    }

    /// Where the list is according to the end record, how long it is, how many it holds, and where it really ends.
    private static func directory(of source: FileSlice) throws -> (offset: Int, length: Int, count: Int, end: Int) {
        // The end record may be followed by a comment of up to 65,535 bytes.
        let tail = min(source.count, 22 + 65_535)
        guard tail >= 22 else { throw ZipError.notAZip }
        let bytes = try source.bytes(at: source.count - tail, count: tail)
        // It reaches to the very end: in a download that was cut off, an archive inside must not pass for the whole.
        guard let found = stride(from: tail - 22, through: 0, by: -1).first(where: {
            bytes[$0] == 0x50 && bytes[$0 + 1] == 0x4B && bytes[$0 + 2] == 0x05 && bytes[$0 + 3] == 0x06
                && $0 + 22 + number(bytes, $0 + 20, 2) == tail
        }) else { throw ZipError.notAZip }
        let endRecord = source.count - tail + found
        var count = number(bytes, found + 10, 2), length = number(bytes, found + 12, 4)
        var offset = number(bytes, found + 16, 4), end = endRecord
        // ZIP64: the numbers that did not fit are in a record of their own, which a locator before the end points to.
        if endRecord >= 20 + 56 {
            let locator = try source.bytes(at: endRecord - 20, count: 20)
            if number(locator, 0, 4) == 0x0706_4B50 {
                var place = number(locator, 8, 8)
                var record = place >= 0 && place <= endRecord - 76 ? try source.bytes(at: place, count: 56) : []
                if record.isEmpty || number(record, 0, 4) != 0x0606_4B50 {
                    place = endRecord - 20 - 56
                    record = try source.bytes(at: place, count: 56)
                }
                guard number(record, 0, 4) == 0x0606_4B50 else { throw ZipError.damaged }
                count = number(record, 32, 8)
                length = number(record, 40, 8)
                offset = number(record, 48, 8)
                end = place
            }
        }
        guard count >= 0, length >= 0, offset >= 0, length <= end else { throw ZipError.damaged }
        return (offset, length, count, end)
    }

    private static func entry(_ list: [UInt8], at: inout Int) -> ZipEntry? {
        guard list.count - at >= 46, number(list, at, 4) == 0x0201_4B50 else { return nil }
        let nameLength = number(list, at + 28, 2), extraLength = number(list, at + 30, 2)
        let whole = 46 + nameLength + extraLength + number(list, at + 32, 2)
        guard list.count - at >= whole else { return nil }
        var size = number(list, at + 24, 4), packed = number(list, at + 20, 4), header = number(list, at + 42, 4)
        var extra = at + 46 + nameLength
        let extraEnd = extra + extraLength
        while extraEnd - extra >= 4 {
            let tag = number(list, extra, 2), length = number(list, extra + 2, 2)
            guard extraEnd - extra - 4 >= length else { break }
            // ZIP64: eight bytes for each number that did not fit, in this order.
            if tag == 1 {
                var place = extra + 4
                func next(_ value: inout Int) {
                    guard value == 0xFFFF_FFFF, place + 8 <= extra + 4 + length else { return }
                    value = number(list, place, 8)
                    place += 8
                }
                next(&size)
                next(&packed)
                next(&header)
            }
            extra += 4 + length
        }
        guard size >= 0, packed >= 0, header >= 0 else { return nil }
        let entry = ZipEntry(
            name: String(decoding: list[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self), size: size, packed: packed,
            modified: UInt32(truncatingIfNeeded: number(list, at + 14, 2) << 16 | number(list, at + 12, 2)),
            header: header, method: number(list, at + 10, 2),
            checksum: UInt32(truncatingIfNeeded: number(list, at + 16, 4)), flags: number(list, at + 8, 2))
        at += whole
        return entry
    }
}

/// zlib's `inflate`, under a name of its own: the reader has a method of that name.
private func zlib_inflate(_ stream: UnsafeMutablePointer<z_stream>) -> Int32 {
    inflate(stream, Z_NO_FLUSH)
}
