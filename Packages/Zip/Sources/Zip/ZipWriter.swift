import Foundation
#if canImport(Darwin)
import zlib
#else
import CZlib
#endif

/// Writes a ZIP to a file, one file after the other, stored as they are: what goes in is packed already.
public struct ZipWriter {
    private let handle: FileHandle
    private var list = Data()
    private var offset = 0
    private var count = 0

    public init(_ url: URL) throws {
        guard FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        handle = try FileHandle(forWritingTo: url)
    }

    /// Files are small: each is in memory for a moment. One of 4 GB or more is refused.
    public mutating func add(_ name: String, _ data: Data) throws {
        guard data.count < 0xFFFF_FFFF else { throw ZipError.tooLarge }
        let checksum = data.withUnsafeBytes {
            UInt32(truncatingIfNeeded: crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, uInt($0.count)))
        }
        let spelled = Data(name.utf8)
        var header = Data()
        // Version 4.5 for ZIP64, names in UTF-8.
        put(&header, 0x0403_4B50, 4)
        put(&header, 45, 2)
        put(&header, 0x0800, 2)
        put(&header, 0, 2)
        put(&header, 0x0021_0000, 4)  // 1 January 1980
        put(&header, Int(checksum), 4)
        put(&header, data.count, 4)
        put(&header, data.count, 4)
        put(&header, spelled.count, 2)
        put(&header, 0, 2)
        header += spelled
        try handle.write(contentsOf: header)
        try handle.write(contentsOf: data)

        let isFar = offset >= 0xFFFF_FFFF
        put(&list, 0x0201_4B50, 4)
        put(&list, 45, 2)
        put(&list, 45, 2)
        put(&list, 0x0800, 2)
        put(&list, 0, 2)
        put(&list, 0x0021_0000, 4)
        put(&list, Int(checksum), 4)
        put(&list, data.count, 4)
        put(&list, data.count, 4)
        put(&list, spelled.count, 2)
        put(&list, isFar ? 12 : 0, 2)
        put(&list, 0, 2)  // comment
        put(&list, 0, 2)  // disk
        put(&list, 0, 2)  // kind
        put(&list, 0, 4)  // rights
        put(&list, isFar ? 0xFFFF_FFFF : offset, 4)
        list += spelled
        if isFar {
            put(&list, 1, 2)
            put(&list, 8, 2)
            put(&list, offset, 8)
        }
        offset += header.count + data.count
        count += 1
    }

    /// Writes the list of contents. Without it the file is not an archive.
    public mutating func finish() throws {
        let start = offset
        var end = list
        let isLarge = count >= 0xFFFF || start >= 0xFFFF_FFFF || list.count >= 0xFFFF_FFFF
        if isLarge {
            put(&end, 0x0606_4B50, 4)
            put(&end, 44, 8)
            put(&end, 45, 2)
            put(&end, 45, 2)
            put(&end, 0, 8)
            put(&end, count, 8)
            put(&end, count, 8)
            put(&end, list.count, 8)
            put(&end, start, 8)
            put(&end, 0x0706_4B50, 4)
            put(&end, 0, 4)
            put(&end, start + list.count, 8)
            put(&end, 1, 4)
        }
        put(&end, 0x0605_4B50, 4)
        put(&end, 0, 4)
        put(&end, min(count, 0xFFFF), 2)
        put(&end, min(count, 0xFFFF), 2)
        put(&end, min(list.count, 0xFFFF_FFFF), 4)
        put(&end, min(start, 0xFFFF_FFFF), 4)
        put(&end, 0, 2)
        try handle.write(contentsOf: end)
        try handle.close()
    }

    private func put(_ data: inout Data, _ value: Int, _ size: Int) {
        for i in 0..<size { data.append(UInt8(truncatingIfNeeded: value >> (8 * i))) }
    }
}
