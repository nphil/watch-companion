import Foundation

/// The raw answers of the last interview with the watch, kept next to the journal for the report the owner shares.
struct InterviewFile {
    private struct Entry: Encodable {
        let question: String
        let time: Date
        /// Empty when none came. Base64 in the file.
        let answer: Data
    }

    private static let folder = URL.applicationSupportDirectory
    private static let prefix = "interview-"

    let url: URL
    private var entries: [Entry] = []

    /// The file of the interview before this launch.
    static var last: URL? {
        (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?
            .first { $0.lastPathComponent.hasPrefix(prefix) }
    }

    /// Replaces the last interview.
    init(at date: Date = .now) {
        while let old = Self.last, (try? FileManager.default.removeItem(at: old)) != nil {}
        let day = date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        url = Self.folder.appending(path: "\(Self.prefix)\(day).json")
    }

    /// Written after every answer, so that nothing is lost when the app is put to sleep.
    mutating func add(_ question: String, _ answer: [UInt8], at date: Date = .now) throws {
        entries.append(Entry(question: question, time: date, answer: Data(answer)))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(entries).write(to: url, options: .atomic)
    }
}
