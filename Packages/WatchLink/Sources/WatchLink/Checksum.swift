/// CRC-16/ARC: guards every message and every file.
public enum Checksum {
    private static let table: [UInt16] = (0..<256).map { index in
        (0..<8).reduce(UInt16(index)) { crc, _ in crc & 1 == 1 ? crc >> 1 ^ 0xA001 : crc >> 1 }
    }

    /// Pass the previous result in `continuing` to check data that arrives in pieces.
    public static func of(_ bytes: some Sequence<UInt8>, continuing crc: UInt16 = 0) -> UInt16 {
        bytes.reduce(crc) { crc, byte in crc >> 8 ^ table[Int(UInt8(truncatingIfNeeded: crc) ^ byte)] }
    }
}
