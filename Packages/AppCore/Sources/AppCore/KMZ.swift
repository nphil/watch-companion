import Foundation
import Outland

/// A KMZ is a ZIP with a KML inside. Only what it takes to get that one file out.
enum KMZ {
    /// `doc.kml`, else the first file ending in `.kml`. Nil when the ZIP is damaged, packed another way than stored or
    /// deflated, or the file is larger than a route may be.
    static func kml(_ data: Data) -> Data? {
        /// The bytes from `at` on, counted from the file's start.
        func bytes(_ at: Int, _ count: Int) -> Data? {
            guard at >= 0, count >= 0, count <= data.count - at else { return nil }
            return data[(data.startIndex + at)..<(data.startIndex + at + count)]
        }
        func number(_ at: Int, _ size: Int) -> Int? {
            bytes(at, size)?.reversed().reduce(0) { $0 << 8 | Int($1) }
        }
        // The central directory is found from the end, where a comment of up to 65,535 bytes may follow.
        let lowest = max(0, data.count - 22 - 65_535)
        guard data.count >= 22,
              let end = stride(from: data.count - 22, through: lowest, by: -1).first(where: { number($0, 4) == 0x0605_4B50 }),
              let entries = number(end + 10, 2), var at = number(end + 16, 4)
        else { return nil }
        var found: (header: Int, method: Int, packed: Int)?
        for _ in 0..<entries {
            guard number(at, 4) == 0x0201_4B50, let flags = number(at + 8, 2), let method = number(at + 10, 2),
                  let packed = number(at + 20, 4), let length = number(at + 28, 2), let extra = number(at + 30, 2),
                  let comment = number(at + 32, 2), let header = number(at + 42, 4), let spelled = bytes(at + 46, length)
            else { return nil }
            let name = String(decoding: spelled, as: UTF8.self).lowercased()
            // The lowest flag: encrypted.
            if name.hasSuffix(".kml"), flags & 1 == 0, found == nil || name == "doc.kml" {
                found = (header, method, packed)
                if name == "doc.kml" { break }
            }
            at += 46 + length + extra + comment
        }
        guard let found, number(found.header, 4) == 0x0403_4B50, let length = number(found.header + 26, 2),
              let extra = number(found.header + 28, 2)
        else { return nil }
        guard let packed = bytes(found.header + 30 + length + extra, found.packed) else { return nil }
        switch found.method {
        case 0: return found.packed <= RouteReader.sizeLimit ? Data(packed) : nil
        case 8: return Inflate.raw([UInt8](packed), limit: RouteReader.sizeLimit).map { Data($0) }
        default: return nil
        }
    }
}
