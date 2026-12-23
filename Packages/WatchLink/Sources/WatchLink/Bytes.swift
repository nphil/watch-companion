/// Reads little-endian fields out of a message. A read past the end throws, so damaged input can never crash the app.
package struct ByteReader {
    package struct Truncated: Error {}

    private let bytes: ArraySlice<UInt8>
    private var position: Int

    package init(_ bytes: ArraySlice<UInt8>) {
        self.bytes = bytes
        position = bytes.startIndex
    }

    package init(_ bytes: [UInt8]) {
        self.init(bytes[...])
    }

    package var remaining: Int { bytes.endIndex - position }

    package mutating func read<T: FixedWidthInteger>(_: T.Type = T.self) throws(Truncated) -> T {
        var value: T = 0
        for (i, byte) in try take(MemoryLayout<T>.size).enumerated() {
            value |= T(truncatingIfNeeded: byte) << (8 * i)
        }
        return value
    }

    package mutating func take(_ count: Int) throws(Truncated) -> ArraySlice<UInt8> {
        guard count >= 0, count <= remaining else { throw Truncated() }
        defer { position += count }
        return bytes[position..<position + count]
    }

    /// Text as the watch writes it: one length byte, then UTF-8.
    package mutating func text() throws(Truncated) -> String {
        String(decoding: try take(Int(try read(UInt8.self))), as: UTF8.self)
    }

    package mutating func rest() -> ArraySlice<UInt8> {
        defer { position = bytes.endIndex }
        return bytes[position...]
    }
}

package extension [UInt8] {
    mutating func append(little value: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }

    /// One length byte, then UTF-8.
    mutating func append(text: String) {
        let utf8 = text.utf8.prefix(255)
        append(UInt8(utf8.count))
        append(contentsOf: utf8)
    }
}
