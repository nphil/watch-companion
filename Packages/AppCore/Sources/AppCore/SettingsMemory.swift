import Foundation
import WatchLink
import WatchStore

/// What the app keeps about a watch's own settings, with that watch's data: the first page as last read, so that it
/// is there at once next time, and the pages never to ask for again.
public struct SettingsMemory: Codable, Equatable, Sendable {
    private var first: SettingsPage?
    /// Pages the watch has answered for, each with its software of then.
    private var read: [Int: String] = [:]
    /// Pages the link was lost over, each with the watch's software of then.
    private var lost: [Int: String] = [:]

    public init() {}

    /// The link was lost while `page` was asked for: not again with this software. A page the watch has answered for
    /// before is not to blame: someone walked away.
    public mutating func lost(page: Int, software: String) {
        if read[page] != software { lost[page] = software }
    }

    public func avoids(_ page: Int, software: String) -> Bool { lost[page] == software }

    public mutating func keep(_ page: SettingsPage, isFirst: Bool, software: String) {
        if isFirst { first = page }
        read[page.number] = software
    }

    /// Whether to ask for the first page at all. Until it was read once, only it can have cost the link: every other
    /// page is reached through it.
    public func asksFirstPage(software: String) -> Bool {
        guard let first else { return !lost.values.contains(software) }
        return !avoids(first.number, software: software)
    }

    /// The first page as it was, nil when there is none to show.
    public func firstPage(software: String) -> SettingsPage? {
        first.flatMap { avoids($0.number, software: software) ? nil : shown($0, software: software) }
    }

    /// A page without the rows and menu items that lead where we do not go.
    public func shown(_ page: SettingsPage, software: String) -> SettingsPage {
        var page = page
        page.rows.removeAll {
            if case .link(let address) = $0.control { avoids(address.page, software: software) } else { false }
        }
        page.menu?.removeAll {
            if case .open(let address) = $0.does { avoids(address.page, software: software) } else { false }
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
