import Foundation

/// Sends a small message to an app on the watch, over the Bluetooth service the watch has for that beside the
/// conversation. One message after the other, each on a line opened for the app. Its text is scrambled with a key that
/// goes ahead of it in the open: what really protects it is the Bluetooth link. Like the exchanges of the conversation it
/// does no sending itself. Layout: the package's README.
struct AppMessenger: Sendable {
    private enum Step { case opening, key, size, pieces, closing }

    /// Seconds the watch may take for one answer.
    private static let patience = 4.0
    /// The most bytes the watch is known to take in one message, and in one piece of it.
    static let limit = 266
    private static let pieceSize = 19

    private struct Job: Sendable {
        var id: String
        /// As it goes out: scrambled with `key`.
        var bytes: [UInt8]
        var key: [UInt8]
    }

    private var waiting: [Job] = []
    private var running: (job: Job, step: Step, until: Double)?
    private var outbox: [[UInt8]] = []
    private var results: [(id: String, isTaken: Bool)] = []

    /// `next` has something.
    var isDue: Bool { !outbox.isEmpty || (running == nil && !waiting.isEmpty) }
    var deadline: Double? { running?.until }

    /// What became of the messages since the last call.
    mutating func takeResults() -> [(id: String, isTaken: Bool)] {
        defer { results.removeAll() }
        return results
    }

    /// `key`: 16 random bytes, new for each message.
    mutating func send(_ message: WatchObject, to id: String, key: [UInt8]) {
        let bytes = message.bytes, padding = (4 - (1 + bytes.count) % 4) % 4
        let plain = [UInt8(padding)] + bytes + Array(repeating: 0, count: padding)
        guard plain.count <= Self.limit, Self.bytes(of: id).count == 16 else { return results.append((id, false)) }
        waiting.append(Job(id: id, bytes: Scrambler.scramble(plain, with: key), key: key))
    }

    mutating func next(now: Double) -> [UInt8]? {
        if outbox.isEmpty, running == nil, !waiting.isEmpty {
            let job = waiting.removeFirst()
            running = (job, .opening, now + Self.patience)
            outbox.append([0, 1] + Self.bytes(of: job.id) + [0])
        }
        return outbox.isEmpty ? nil : outbox.removeFirst()
    }

    /// Every answer ends with a verdict: 0 is fine.
    mutating func receive(_ packet: [UInt8], now: Double) {
        guard let (job, step, _) = running else { return }
        func isAnswer(_ start: [UInt8]) -> Bool { packet.starts(with: start) && packet.count > start.count }
        let isFine = packet.last == 0
        switch step {
        case .opening where isAnswer([0, 1]):
            guard isFine else { return end(false) }  // there is no such app, or it takes no messages
            go(to: .key, now, [0xF1, 5] + job.key + [0])
        case .key where isAnswer([0xF1, 2, 5]):
            guard isFine else { return close(false, now) }
            var size: [UInt8] = [0xF1, 0, 2]
            size.append(little: UInt32(job.bytes.count))
            go(to: .size, now, size)
        case .size where isAnswer([0xF1, 2, 0]):
            guard isFine else { return close(false, now) }
            let pieces = stride(from: 0, to: job.bytes.count, by: Self.pieceSize).enumerated().map { number, start in
                [UInt8(number << 4 | 1)] + job.bytes[start..<min(start + Self.pieceSize, job.bytes.count)]
            }
            var last: [UInt8] = [0xF1, 1, UInt8(pieces.count)]
            last.append(little: Checksum.of(job.bytes))
            outbox += pieces
            go(to: .pieces, now, last)
        case .pieces where isAnswer([0xF1, 2, 2]):
            close(isFine, now)
        case .closing where packet.starts(with: [0, 2]):
            running = nil
        default:
            break  // nothing the app asked for
        }
    }

    mutating func expire(now: Double) {
        guard let (_, step, until) = running, until <= now else { return }
        if step == .closing { running = nil } else { close(false, now) }
    }

    private mutating func go(to step: Step, _ now: Double, _ packet: [UInt8]) {
        running?.step = step
        running?.until = now + Self.patience
        outbox.append(packet)
    }

    private mutating func close(_ isTaken: Bool, _ now: Double) {
        if let id = running?.job.id { results.append((id, isTaken)) }
        go(to: .closing, now, [0, 2, 1])
    }

    private mutating func end(_ isTaken: Bool) {
        if let id = running?.job.id { results.append((id, isTaken)) }
        running = nil
    }

    private static func bytes(of id: String) -> [UInt8] {
        let digits = Array(id)
        return stride(from: 0, to: digits.count - 1, by: 2).compactMap { UInt8(String(digits[$0...$0 + 1]), radix: 16) }
    }
}

/// Corrected Block TEA (XXTEA, public domain) over 32-bit little-endian words.
package enum Scrambler {
    /// `bytes` in whole words, two at least; the key has 16 bytes.
    package static func scramble(_ bytes: [UInt8], with key: [UInt8]) -> [UInt8] {
        var words = words(bytes)
        let key = Self.words(key), count = words.count
        var last = words[count - 1], sum: UInt32 = 0
        for _ in 0..<(6 + 52 / count) {
            sum &+= 0x9E37_79B9
            let shift = Int(sum >> 2 & 3)
            for i in 0..<count {
                words[i] &+= mix(last, words[(i + 1) % count], sum, key[i & 3 ^ shift])
                last = words[i]
            }
        }
        return Self.bytes(words)
    }

    package static func unscramble(_ bytes: [UInt8], with key: [UInt8]) -> [UInt8] {
        var words = words(bytes)
        let key = Self.words(key), count = words.count, rounds = 6 + 52 / count
        var next = words[0], sum = UInt32(truncatingIfNeeded: rounds) &* 0x9E37_79B9
        for _ in 0..<rounds {
            let shift = Int(sum >> 2 & 3)
            for i in (0..<count).reversed() {
                words[i] &-= mix(words[(i + count - 1) % count], next, sum, key[i & 3 ^ shift])
                next = words[i]
            }
            sum &-= 0x9E37_79B9
        }
        return Self.bytes(words)
    }

    private static func mix(_ before: UInt32, _ after: UInt32, _ sum: UInt32, _ key: UInt32) -> UInt32 {
        let first = (before >> 5 ^ after << 2) &+ (after >> 3 ^ before << 4)
        let second = (sum ^ after) &+ (key ^ before)
        return first ^ second
    }

    private static func words(_ bytes: [UInt8]) -> [UInt32] {
        stride(from: 0, to: bytes.count, by: 4).map { start in
            bytes[start..<min(start + 4, bytes.count)].enumerated().reduce(0) { $0 | UInt32($1.element) << (8 * $1.offset) }
        }
    }

    private static func bytes(_ words: [UInt32]) -> [UInt8] {
        var out: [UInt8] = []
        for word in words { out.append(little: word) }
        return out
    }
}
