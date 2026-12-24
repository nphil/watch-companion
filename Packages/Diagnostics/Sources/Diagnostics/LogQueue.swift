import Foundation

/// How much a line of the journal says: single packets and confirmations, what happened, or what went wrong.
public enum LogLevel: Int, Comparable, Sendable {
    case detail, normal, problem

    public static func < (a: LogLevel, b: LogLevel) -> Bool { a.rawValue < b.rawValue }
}

/// The lines that still have to go, oldest first. They take at most `limit` bytes: then the oldest go, and the next
/// message says how many are missing.
public struct LogQueue: Sendable {
    /// ntfy turns a longer text into a file.
    public static let messageLimit = 4096

    public struct Line: Equatable, Sendable {
        public let id: Int
        public let level: LogLevel
        public let text: String
    }

    /// One message's worth of lines.
    public struct Message: Equatable, Sendable {
        public let text: String
        public let level: LogLevel
        /// The newest line in it, and how many missing ones it tells of.
        public let last, missing: Int
    }

    private let limit: Int
    public private(set) var lines: [Line] = []
    public private(set) var missing = 0
    /// The size of `saved`, without the line about the missing ones.
    private var bytes = 0
    private var nextID = 0

    public init(limit: Int = 1_000_000) {
        self.limit = limit
    }

    /// Takes back what `saved` and `record` wrote.
    public init(saved: Data, limit: Int = 1_000_000) {
        self.limit = limit
        for row in String(decoding: saved, as: UTF8.self).split(separator: "\n") {
            let parts = row.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            if parts[0] == "-" {
                missing += Int(parts[1]) ?? 0
            } else if let level = Int(parts[0]).flatMap(LogLevel.init) {
                append(String(parts[1]), level)
            }
        }
        trim()
    }

    public var isEmpty: Bool { lines.isEmpty }
    public var hasProblem: Bool { lines.contains { $0.level == .problem } }

    /// The whole queue, to write to a file.
    public var saved: Data {
        var text = missing > 0 ? "-\t\(missing)\n" : ""
        for line in lines { text += "\(line.level.rawValue)\t\(line.text)\n" }
        return Data(text.utf8)
    }

    /// Adds a line. Gives the bytes to append to the file, or nil when old lines went and it has to be written anew.
    public mutating func add(_ text: String, _ level: LogLevel) -> Data? {
        let text = text.replacingOccurrences(of: "\n", with: " ")
        append(text, level)
        return trim() ? nil : Data("\(level.rawValue)\t\(text)\n".utf8)
    }

    private mutating func append(_ text: String, _ level: LogLevel) {
        lines.append(Line(id: nextID, level: level, text: text))
        nextID += 1
        bytes += text.utf8.count + 3
    }

    /// Down to three quarters, so that the file is not written anew with every further line.
    @discardableResult
    private mutating func trim() -> Bool {
        guard bytes > limit else { return false }
        var count = 0
        while bytes > limit / 4 * 3, count < lines.count {
            bytes -= lines[count].text.utf8.count + 3
            count += 1
        }
        lines.removeFirst(count)
        missing += count
        return true
    }

    /// The oldest lines that fit one message, under a first line that numbers the launch and the message.
    public func message(launch: Int, number: Int) -> Message? {
        guard let first = lines.first else { return nil }
        var text = "launch=\(launch) message=\(number)" + (missing > 0 ? " missing=\(missing)" : "")
        var size = text.utf8.count
        var level = first.level
        var last = first.id
        for line in lines {
            var next = line.text
            if size + 1 + next.utf8.count > Self.messageLimit {
                // A line too long for any message is cut; else it waits for the next one.
                guard line.id == first.id else { break }
                next = Self.cut(next, to: Self.messageLimit - size - 1)
            }
            text += "\n" + next
            size += 1 + next.utf8.count
            level = max(level, line.level)
            last = line.id
        }
        return Message(text: text, level: level, last: last, missing: missing)
    }

    /// The server took this message, or never will: its lines go.
    public mutating func remove(_ message: Message, wasTaken: Bool = true) {
        let count = lines.prefix { $0.id <= message.last }.count
        for line in lines.prefix(count) { bytes -= line.text.utf8.count + 3 }
        lines.removeFirst(count)
        missing = wasTaken ? max(0, missing - message.missing) : missing + count
    }

    /// Cut between characters, with a mark that there was more.
    private static func cut(_ text: String, to limit: Int) -> String {
        var result = ""
        var size = "…".utf8.count
        for character in text {
            size += String(character).utf8.count
            if size > limit { break }
            result.append(character)
        }
        return result + "…"
    }
}
