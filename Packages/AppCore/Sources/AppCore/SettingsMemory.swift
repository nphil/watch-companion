import Foundation
import WatchLink
import WatchStore

/// What the app keeps about a watch's own settings, with that watch's data: the first page as last read, so that it
/// is there at once next time, and the pages never to ask for again.
public struct SettingsMemory: Codable, Equatable, Sendable {
    private var first: SettingsPage?
    /// Pages the link was lost over, each with the watch's software of then.
    private var lost: [Int: String] = [:]
    /// The number of the first page, once it was read or blamed.
    private var firstNumber: Int?

    public init() {}

    /// The link was lost while `page` was asked for: not again with this software.
    public mutating func lost(page: Int, software: String) {
        lost[page] = software
    }

    public func avoids(_ page: Int, software: String) -> Bool { lost[page] == software }

    public mutating func keep(first page: SettingsPage) {
        first = page
        firstNumber = page.number
    }

    /// Whether to ask for the first page at all.
    public func asksFirstPage(software: String) -> Bool {
        firstNumber.map { !avoids($0, software: software) } ?? true
    }

    /// The first page as it was, nil when there is none to show.
    public func firstPage(software: String) -> SettingsPage? {
        first.flatMap { avoids($0.number, software: software) ? nil : shown($0, software: software) }
    }

    /// A page without the rows that lead where we do not go.
    public func shown(_ page: SettingsPage, software: String) -> SettingsPage {
        var page = page
        page.rows.removeAll {
            if case .link(let address) = $0.control { avoids(address.page, software: software) } else { false }
        }
        return page.withoutEmptyHeaders()
    }
}

extension WatchStore {
    private static let settingsKey = "app.settings"

    public var settingsMemory: SettingsMemory {
        (try? value(for: Self.settingsKey)).flatMap { try? JSONDecoder().decode(SettingsMemory.self, from: Data($0.utf8)) }
            ?? SettingsMemory()
    }

    public func remember(_ memory: SettingsMemory) throws {
        try set(String(decoding: try JSONEncoder().encode(memory), as: UTF8.self), for: Self.settingsKey)
    }
}

/// The watch's answers about its settings as they came, the newest of each page opened, for the report the owner
/// shares. They hold what the watch knows about him.
public struct SettingsAnswers: Sendable {
    public let file: URL

    public init(folder: URL) {
        file = folder.appending(path: "settings-answers.json")
    }

    public func keep(page: Int, isValues: Bool, bytes: [UInt8]) throws {
        var pages = (try? Data(contentsOf: file))
            .flatMap { try? JSONDecoder().decode([String: [String: Data]].self, from: $0) } ?? [:]
        pages[String(page), default: [:]][isValues ? "values" : "page"] = Data(bytes)
        try JSONEncoder().encode(pages).write(to: file, options: .atomic)
    }

    public func remove() {
        try? FileManager.default.removeItem(at: file)
    }
}
