import Foundation
#if canImport(Darwin)
import zlib
#else
import CZlib
#endif

/// Archives as other programs write them, for tests.
public enum PretendZip {
    public struct File: Sendable {
        public var name: String
        public var content: [UInt8]
        public var isDeflated: Bool
        /// DOS date and time, date in the upper half.
        public var modified: UInt32

        public init(_ name: String, _ content: [UInt8], isDeflated: Bool = true, modified: UInt32 = 0x5921_0000) {
            (self.name, self.content, self.isDeflated, self.modified) = (name, content, isDeflated, modified)
        }
    }

    /// `isZip64` writes every size and place into the ZIP64 fields, as programs do for large archives.
    public static func archive(_ files: [File], isZip64: Bool = false) -> [UInt8] {
        var out: [UInt8] = [], list: [UInt8] = []
        for file in files {
            let packed = file.isDeflated ? deflate(file.content) : file.content
            let checksum = Int(file.content.withUnsafeBufferPointer { crc32(0, $0.baseAddress, uInt($0.count)) })
            let name = Array(file.name.utf8)
            let offset = out.count
            func sizes(_ to: inout [UInt8]) {
                put(&to, checksum, 4)
                put(&to, isZip64 ? 0xFFFF_FFFF : packed.count, 4)
                put(&to, isZip64 ? 0xFFFF_FFFF : file.content.count, 4)
            }
            put(&out, 0x0403_4B50, 4)
            put(&out, 45, 2)
            put(&out, 0, 2)
            put(&out, file.isDeflated ? 8 : 0, 2)
            put(&out, Int(file.modified), 4)
            sizes(&out)
            put(&out, name.count, 2)
            put(&out, 0, 2)
            out += name
            out += packed

            put(&list, 0x0201_4B50, 4)
            put(&list, 45, 2)
            put(&list, 45, 2)
            put(&list, 0, 2)
            put(&list, file.isDeflated ? 8 : 0, 2)
            put(&list, Int(file.modified), 4)
            sizes(&list)
            put(&list, name.count, 2)
            put(&list, isZip64 ? 28 : 0, 2)
            put(&list, 0, 2)
            put(&list, 0, 2)
            put(&list, 0, 2)
            put(&list, 0, 4)
            put(&list, isZip64 ? 0xFFFF_FFFF : offset, 4)
            list += name
            if isZip64 {
                put(&list, 1, 2)
                put(&list, 24, 2)
                put(&list, file.content.count, 8)
                put(&list, packed.count, 8)
                put(&list, offset, 8)
            }
        }
        let start = out.count
        out += list
        if isZip64 {
            put(&out, 0x0606_4B50, 4)
            put(&out, 44, 8)
            put(&out, 45, 2)
            put(&out, 45, 2)
            put(&out, 0, 8)
            put(&out, files.count, 8)
            put(&out, files.count, 8)
            put(&out, list.count, 8)
            put(&out, start, 8)
            put(&out, 0x0706_4B50, 4)
            put(&out, 0, 4)
            put(&out, start + list.count, 8)
            put(&out, 1, 4)
        }
        put(&out, 0x0605_4B50, 4)
        put(&out, 0, 4)
        put(&out, isZip64 ? 0xFFFF : files.count, 2)
        put(&out, isZip64 ? 0xFFFF : files.count, 2)
        put(&out, isZip64 ? 0xFFFF_FFFF : list.count, 4)
        put(&out, isZip64 ? 0xFFFF_FFFF : start, 4)
        put(&out, 0, 2)
        return out
    }

    static func deflate(_ bytes: [UInt8]) -> [UInt8] {
        var stream = z_stream()
        deflateInit2_(&stream, 6, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION,
                      Int32(MemoryLayout<z_stream>.size))
        defer { deflateEnd(&stream) }
        var out = [UInt8](repeating: 0, count: Int(deflateBound(&stream, uLong(bytes.count))) + 16)
        let room = out.count
        var input = bytes
        input.withUnsafeMutableBufferPointer { from in
            out.withUnsafeMutableBufferPointer { to in
                (stream.next_in, stream.avail_in) = (from.baseAddress, uInt(from.count))
                (stream.next_out, stream.avail_out) = (to.baseAddress, uInt(room))
                _ = zlib_deflate(&stream)
            }
        }
        return Array(out[..<(room - Int(stream.avail_out))])
    }

    private static func put(_ data: inout [UInt8], _ value: Int, _ size: Int) {
        for i in 0..<size { data.append(UInt8(truncatingIfNeeded: value >> (8 * i))) }
    }
}

/// zlib's `deflate`, under a name of its own: there is a method of that name.
private func zlib_deflate(_ stream: UnsafeMutablePointer<z_stream>) -> Int32 {
    deflate(stream, Z_FINISH)
}
