import Foundation
import Observation

/// What happened on the link, kept across launches: the only witness of what the app does while nobody looks.
@MainActor
@Observable
final class Journal {
    /// The report has to fit into a chat message: 256 KB is a common limit.
    private static let limit = 240_000
    private static let stamp = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .current)

    private(set) var lines: [String] = []
    let file = URL.applicationSupportDirectory.appending(path: "journal.txt")
    @ObservationIgnored private var size = 0

    init() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        cut()
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        lines = text.split(separator: "\n").suffix(500).map(String.init)
    }

    func note(_ text: String, at date: Date = .now) {
        let line = "\(date.formatted(Self.stamp)) \(text)"
        lines.append(line)
        if lines.count > 1000 { lines.removeFirst(500) }
        let data = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: file)
        }
        size += data.count
        if size > Self.limit { cut() }
    }

    /// Keeps the newer half of a file that has grown too long.
    private func cut() {
        guard var data = try? Data(contentsOf: file) else { return }
        if data.count > Self.limit {
            data = data.suffix(Self.limit / 2)
            if let end = data.firstIndex(of: UInt8(ascii: "\n")) { data = data.suffix(from: end + 1) }
            try? data.write(to: file, options: .atomic)
        }
        size = data.count
    }
}
