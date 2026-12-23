import Foundation
import Observation

/// What happened on the link, kept across launches: the only witness of what the app does while nobody looks.
@MainActor
@Observable
final class Journal {
    private static let limit = 400_000
    private static let stamp = Date.ISO8601FormatStyle(includingFractionalSeconds: true, timeZone: .current)

    private(set) var lines: [String] = []
    let file = URL.applicationSupportDirectory.appending(path: "journal.txt")

    init() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        lines = text.split(separator: "\n").suffix(500).map(String.init)
        if text.utf8.count > Self.limit { try? Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file) }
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
    }
}
