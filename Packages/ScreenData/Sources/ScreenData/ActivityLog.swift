import Foundation
import WatchData
import WatchStore

extension Doing {
    /// The group as a chip and a heading name it.
    public var kind: String {
        switch self {
        case .hiking: "Hike"
        case .running: "Run"
        case .walking: "Walk"
        case .cycling: "Ride"
        case .swimming: "Swim"
        case .strength: "Strength"
        case .other: "Other"
        }
    }

    /// What somebody types for it.
    var searched: [String] {
        switch self {
        case .hiking: ["hike", "hiking"]
        case .running: ["run", "running"]
        case .walking: ["walk", "walking"]
        case .cycling: ["ride", "riding", "bike", "cycling"]
        case .swimming: ["swim", "swimming"]
        case .strength: ["strength"]
        case .other: ["other", "activity"]
        }
    }
}

/// A sum of activities. Minutes and metres.
public struct LogFigures: Equatable, Sendable {
    public var count = 0
    public var time = 0.0
    public var distance = 0.0
    public var climb = 0.0

    public init() {}

    mutating func add(_ row: ActivityRow) {
        count += 1
        time += row.length
        distance += row.distance ?? 0
        climb += Double(row.climb ?? 0)
    }
}

public struct LogMonth: Equatable, Sendable, Identifiable {
    /// Years times twelve plus the month from 0.
    public var id: Int
    /// The newest first.
    public var rows: [ActivityRow]
    public var total = LogFigures()

    public var year: Int { id / 12 }
    public var month: Int { id % 12 }
}

public struct LogYear: Equatable, Sendable, Identifiable {
    public struct Month: Equatable, Sendable {
        public var total = LogFigures()
        public var sports: [Doing: LogFigures] = [:]
    }

    public var id: Int
    public var months = Array(repeating: Month(), count: 12)
    public var total = LogFigures()
}

/// Every activity, ready to be searched and summed: read once, then only filtered.
public struct ActivityLog: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        var row: ActivityRow
        var month: Int
        var words: [String]
    }

    /// What is left after a search and a chip.
    public struct Shown: Equatable, Sendable {
        /// The newest first.
        public var months: [LogMonth] = []
        /// The oldest first, without the years that have nothing.
        public var years: [LogYear] = []

        public init() {}
    }

    /// The newest first.
    var items: [Item]
    /// The groups there are, the commonest first.
    public private(set) var sports: [Doing]

    public var count: Int { items.count }

    public static let none = ActivityLog(rows: [], monthNames: Words().monthNames)

    /// `monthNames` are January to December as the iPhone writes them.
    init(rows: [ActivityRow], monthNames: [String]) {
        let months = monthNames.map { Self.fold($0) }
        var counts: [Doing: Int] = [:]
        items = rows.map { row in
            let (year, month) = Self.month(of: row.day)
            counts[row.doing, default: 0] += 1
            let words = Self.words(row.name ?? "") + row.doing.searched + [months[month], "\(year)"]
            return Item(row: row, month: year * 12 + month, words: words)
        }
        sports = counts.sorted { ($0.value, $1.key.rawValue) > ($1.value, $0.key.rawValue) }.map(\.key)
    }

    /// Every word typed has to begin one of an activity's words: "hike oct", "2024 run".
    public func shown(search: String = "", sport: Doing? = nil) -> Shown {
        let typed = Self.words(search)
        var shown = Shown()
        var years: [Int: LogYear] = [:]
        for item in items {
            if let sport, item.row.doing != sport { continue }
            guard typed.allSatisfy({ part in item.words.contains { $0.hasPrefix(part) } }) else { continue }
            if shown.months.last?.id != item.month { shown.months.append(LogMonth(id: item.month, rows: [])) }
            let last = shown.months.count - 1
            shown.months[last].rows.append(item.row)
            shown.months[last].total.add(item.row)
            let year = item.month / 12, month = item.month % 12
            var sum = years[year] ?? LogYear(id: year)
            sum.total.add(item.row)
            sum.months[month].total.add(item.row)
            sum.months[month].sports[item.row.doing, default: LogFigures()].add(item.row)
            years[year] = sum
        }
        shown.years = years.values.sorted { $0.id < $1.id }
        return shown
    }

    /// The year and the month from 0 of a day since 1970.
    static func month(of day: Int) -> (year: Int, month: Int) {
        // Howard Hinnant's civil_from_days, which counts years from March.
        let z = day + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let month = mp < 10 ? mp + 2 : mp - 10
        return (yoe + era * 400 + (month < 2 ? 1 : 0), month)
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func words(_ text: String) -> [String] {
        fold(text).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

extension Words {
    /// January to December, standing alone.
    public var monthNames: [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        return calendar.standaloneMonthSymbols
    }

    /// "214 h"; under an hour "40 min".
    public func hours(_ minutes: Double) -> String {
        minutes < 59.5 ? length(minutes) : "\(number(minutes / 60))\u{A0}h"
    }

    /// "612 mi": a total needs no tenths.
    public func wholeDistance(_ metres: Double) -> String {
        "\(number(metres / (isImperial ? 1609.344 : 1000)))\u{A0}\(isImperial ? "mi" : "km")"
    }
}

extension Pages {
    /// All activities as light rows. Reads them in one go: the clock's offsets too.
    public func activityLog(monthNames: [String]) throws -> ActivityLog {
        ActivityLog(rows: try allRows(), monthNames: monthNames)
    }

    func allRows() throws -> [ActivityRow] {
        let all = try store.activities(limit: .max)
        guard let newest = all.first, let oldest = all.last else { return [] }
        let offsets = try offsets(days: oldest.start / 86400..<newest.start / 86400 + 1)
        return all.map { ActivityRow($0, offsets: offsets) }
    }

    /// Since when, and how much of each there is.
    public func held() throws -> Holdings { try store.holdings() }

    /// For good; the watch's file stays.
    public func remove(activity id: String) throws { try store.remove(activity: id) }
}
