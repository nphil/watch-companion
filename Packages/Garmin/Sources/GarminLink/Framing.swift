/// Consistent-overhead byte stuffing: a message travels as `00 blocks 00`, and no zero occurs inside.
/// A block is a code byte `n` and `n - 1` data bytes; a zero follows each block except one with code `FF` and the last.
package enum Framing {
    package static func encode(_ message: [UInt8]) -> [UInt8] {
        var out: [UInt8] = [0, 0]
        out.reserveCapacity(message.count + message.count / 254 + 4)
        var code = 1  // where the current block's code byte goes
        for (i, byte) in message.enumerated() {
            if byte != 0 { out.append(byte) }
            let full = out.count - code == 0xFF
            if byte == 0 || (full && i + 1 < message.count) {
                out[code] = UInt8(out.count - code)
                code = out.count
                out.append(0)
            }
        }
        out[code] = UInt8(out.count - code)
        out.append(0)
        return out
    }
}

/// Rebuilds messages from packets, whatever way they were cut. After damage it carries on at the next frame.
package struct FrameDecoder: Sendable {
    /// Larger than any message the watch sends (it announces 4,000 bytes).
    private static let limit = 70_000

    private var message: [UInt8] = []
    private var left = 0
    private var zeroFollows = false
    private var started = false

    package init() {}

    package mutating func feed(_ bytes: ArraySlice<UInt8>, _ found: ([UInt8]) -> Void) {
        for byte in bytes {
            if byte == 0 {
                if started, left == 0 { found(message) }
                message.removeAll(keepingCapacity: true)
                (left, zeroFollows, started) = (0, false, false)
            } else if left > 0 {
                message.append(byte)
                left -= 1
            } else if message.count < Self.limit {
                if zeroFollows { message.append(0) }
                (left, zeroFollows, started) = (Int(byte) - 1, byte != 0xFF, true)
            }
        }
    }
}
