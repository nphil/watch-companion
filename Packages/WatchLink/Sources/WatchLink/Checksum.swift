/// CRC-16/ARC: guards every message and every file.
public enum Checksum {
    @usableFromInline static let table: [UInt16] = (0..<256).map { index in
        (0..<8).reduce(UInt16(index)) { crc, _ in crc & 1 == 1 ? crc >> 1 ^ 0xA001 : crc >> 1 }
    }

    /// Pass the previous result in `continuing` to check data that arrives in pieces.
    /// Inlinable, because whole files go through it from other packages.
    @inlinable
    public static func of(_ bytes: some Sequence<UInt8>, continuing crc: UInt16 = 0) -> UInt16 {
        let table = table
        var crc = crc
        for byte in bytes { crc = crc >> 8 ^ table[Int(UInt8(truncatingIfNeeded: crc) ^ byte)] }
        return crc
    }
}
