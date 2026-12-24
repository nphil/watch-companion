// The watch's own settings: pages of rows the app can draw, named and worded by the watch. Each brand reads them its
// own way and hands them on in these shapes; a change goes back the same way.

/// A page of the watch's settings.
public struct SettingsPage: Codable, Equatable, Sendable {
    public var number: Int
    public var title: String
    public var rows: [SettingsRow]
    /// What a page without rows says, for example "No Settings".
    public var emptyText: String?
    /// The page in a few words of the watch, for the rows elsewhere whose `valuePage` it is.
    public var summary: String?
    /// What the watch offers for the page as a whole. Optional, so a page kept without it still reads.
    public var menu: [SettingsMenuItem]?

    public init(number: Int, title: String, rows: [SettingsRow], emptyText: String? = nil, summary: String? = nil) {
        self.number = number
        self.title = title
        self.rows = rows
        self.emptyText = emptyText
        self.summary = summary
    }

    public func row(_ id: Int) -> SettingsRow? { rows.first { $0.id == id } }

    /// Without the headers that have no row under them.
    public func withoutEmptyHeaders() -> SettingsPage {
        var page = self
        page.rows = rows.indices.filter { i in
            rows[i].control != .header || (i + 1 < rows.count && rows[i + 1].control != .header)
        }.map { rows[$0] }
        return page
    }

    /// The rows whose value stands on `page` show what it says now.
    public func taking(summaryOf page: SettingsPage) -> SettingsPage {
        var next = self
        for i in rows.indices where rows[i].valuePage?.page == page.number { next.rows[i].value = page.summary }
        return next
    }

    /// Read again, before the pages that hold the value of some rows: those rows keep what they showed.
    public func keepingValues(of known: SettingsPage?) -> SettingsPage {
        var next = self
        for i in rows.indices where rows[i].valuePage != nil { next.rows[i].value = known?.row(rows[i].id)?.value }
        return next
    }

    /// The page as it should look the moment a row is changed, before the watch answered.
    public func applying(_ change: SettingsChange, to row: Int) -> SettingsPage {
        var page = self
        guard let i = rows.firstIndex(where: { $0.id == row }) else { return page }
        if change == .add { return page.adding(i) }
        page.rows[i].apply(change)
        return page
    }

    /// The thing of an addable row moves up to the list above it, at its end.
    private func adding(_ i: Int) -> SettingsPage {
        var page = self
        guard case .addable(let item) = rows[i].control else { return page }
        for above in rows.indices[..<i].reversed() {
            if case .list(var list) = rows[above].control {
                list.items.append(item)
                page.rows[above].control = .list(list)
                page.rows.remove(at: i)
                return page.withoutEmptyHeaders()
            }
        }
        return page
    }
}

/// Where a page is: hand it back to the watch to get it.
public struct SettingsAddress: Codable, Hashable, Sendable {
    public var page: Int
    /// The brand's own, meaning nothing to the app.
    public var token: [UInt8]?

    public init(page: Int, token: [UInt8]? = nil) {
        self.page = page
        self.token = token
    }
}

public struct SettingsRow: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var title: String
    /// What the row shows as its value, worded by the watch.
    public var value: String?
    /// The page whose `summary` is this row's value, when the watch says it only there.
    public var valuePage: SettingsAddress?
    public var isDisabled: Bool
    public var control: SettingsControl

    public init(id: Int, title: String, value: String? = nil, valuePage: SettingsAddress? = nil,
                isDisabled: Bool = false, control: SettingsControl = .plain) {
        self.id = id
        self.title = title
        self.value = value
        self.valuePage = valuePage
        self.isDisabled = isDisabled
        self.control = control
    }
}

/// Something the watch offers for a whole page, in its words.
public struct SettingsMenuItem: Codable, Equatable, Sendable {
    public enum Does: Codable, Equatable, Sendable {
        /// Opens a page, like a row.
        case open(SettingsAddress)
        /// Does something with what the page is about, asked about first: with the watch's question when it has one.
        case act(SettingsConfirmation?)
    }

    public var id: Int
    public var title: String
    public var does: Does

    public init(id: Int, title: String, does: Does) {
        self.id = id
        self.title = title
        self.does = does
    }
}

/// Things to put in order, and perhaps to remove.
public struct SettingsList: Codable, Equatable, Sendable {
    public var items: [SettingsListItem]
    /// Asked before one is removed.
    public var confirmation: SettingsConfirmation?

    public init(_ items: [SettingsListItem], confirmation: SettingsConfirmation? = nil) {
        self.items = items
        self.confirmation = confirmation
    }
}

public struct SettingsListItem: Codable, Equatable, Identifiable, Sendable {
    public var id: Int
    public var title: String
    public var isRemovable: Bool
    /// A symbol of the system that stands for it, when there is a fitting one.
    public var symbol: String?

    public init(id: Int, title: String, isRemovable: Bool = false, symbol: String? = nil) {
        self.id = id
        self.title = title
        self.isRemovable = isRemovable
        self.symbol = symbol
    }
}

public enum SettingsControl: Codable, Equatable, Sendable {
    case header
    /// The row's title is the list's, and may be empty.
    case list(SettingsList)
    /// Something that can join the list above with a tap: the item it becomes there.
    case addable(SettingsListItem)
    /// Some switches ask before they are moved.
    case toggle(isOn: Bool, confirmation: SettingsConfirmation?)
    case choice(SettingsChoices)
    case wholeNumber(SettingsNumber)
    case decimal(SettingsNumber)
    /// Seconds.
    case duration(SettingsSpan)
    /// Seconds since midnight.
    case timeOfDay(seconds: Int?, is24Hour: Bool)
    case date(SettingsDate?, earliest: SettingsDate?, latest: SettingsDate?)
    /// Centimetres, or inches when `isImperial`.
    case height(Int?, isImperial: Bool)
    case text(SettingsText)
    /// Something to do with a tap.
    case action(SettingsConfirmation?)
    case link(SettingsAddress)
    /// Nothing to tap.
    case plain
}

public struct SettingsChoices: Codable, Equatable, Sendable {
    public var options: [SettingsChoice]
    public var selected: Int?
    /// The list's own title, if it has one.
    public var title: String?
    /// The watch wants the list closed after a choice.
    public var closes: Bool

    public init(_ options: [SettingsChoice], selected: Int? = nil, title: String? = nil, closes: Bool = true) {
        self.options = options
        self.selected = selected
        self.title = title
        self.closes = closes
    }
}

public struct SettingsChoice: Codable, Equatable, Sendable {
    public var title: String
    public var detail: String?
    /// Asked before this one is chosen.
    public var confirmation: SettingsConfirmation?

    public init(_ title: String, detail: String? = nil, confirmation: SettingsConfirmation? = nil) {
        self.title = title
        self.detail = detail
        self.confirmation = confirmation
    }
}

public struct SettingsNumber: Codable, Equatable, Sendable {
    public var value: Double?
    public var least: Double
    public var most: Double
    public var step: Double
    /// Digits after the point; none for a whole number.
    public var digits: Int
    public var unit: String?

    public init(_ value: Double?, least: Double, most: Double, step: Double = 1, digits: Int = 0,
                unit: String? = nil) {
        self.value = value
        self.least = least
        self.most = max(least, most)
        self.step = step > 0 ? step : 1
        self.digits = digits
        self.unit = unit
    }

    /// As the app writes a value of this row until the watch worded it.
    public func written(_ value: Double) -> String {
        let number = digits > 0 ? Self.fixed(value, digits) : String(Int(value.rounded()))
        return unit.map { $0.isEmpty ? number : "\(number) \($0)" } ?? number
    }

    private static func fixed(_ value: Double, _ digits: Int) -> String {
        var scale = 1.0
        for _ in 0..<min(digits, 6) { scale *= 10 }
        let scaled = Int((abs(value) * scale).rounded())
        let fraction = String(scaled % Int(scale))
        return (value < 0 && scaled != 0 ? "-" : "") + "\(scaled / Int(scale))."
            + String(repeating: "0", count: max(0, min(digits, 6) - fraction.count)) + fraction
    }
}

/// A range of seconds.
public struct SettingsSpan: Codable, Equatable, Sendable {
    public var seconds: Int?
    public var least: Int
    public var most: Int
    public var step: Int

    public init(_ seconds: Int?, least: Int = 0, most: Int, step: Int = 1) {
        self.seconds = seconds
        self.least = least
        self.most = max(least, most)
        self.step = max(1, step)
    }

    /// 90 is "1:30", 3900 is "1:05:00".
    public static func written(_ seconds: Int) -> String {
        let (hours, minutes, rest) = (seconds / 3600, seconds / 60 % 60, seconds % 60)
        return (hours > 0 ? "\(hours):\(two(minutes))" : "\(minutes)") + ":\(two(rest))"
    }

    static func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
}

public struct SettingsDate: Codable, Equatable, Sendable {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        (self.year, self.month, self.day) = (year, month, day)
    }
}

public struct SettingsText: Codable, Equatable, Sendable {
    public enum Keyboard: String, Codable, Sendable {
        case text, wholeNumber, decimal
    }

    public var text: String
    /// The most characters it takes.
    public var limit: Int?
    public var keyboard: Keyboard

    public init(_ text: String, limit: Int? = nil, keyboard: Keyboard = .text) {
        self.text = text
        self.limit = limit
        self.keyboard = keyboard
    }
}

/// What the watch asks before something is done.
public struct SettingsConfirmation: Codable, Equatable, Sendable {
    public var title: String?
    public var text: String?
    public var yes: String
    public var no: String
    public var isDestructive: Bool

    public init(title: String? = nil, text: String? = nil, yes: String, no: String, isDestructive: Bool = false) {
        self.title = title
        self.text = text
        self.yes = yes
        self.no = no
        self.isDestructive = isDestructive
    }
}

/// Something the watch says about a change, in its own words.
public struct SettingsMessage: Equatable, Sendable {
    public var title: String?
    public var text: String?
    public var button: String?

    public init(title: String? = nil, text: String? = nil, button: String? = nil) {
        self.title = title
        self.text = text
        self.button = button
    }
}

public enum SettingsChange: Equatable, Sendable {
    case toggle(Bool)
    /// The number of the choice, from 0.
    case choose(Int)
    case wholeNumber(Int)
    case decimal(Double)
    case duration(Int)
    case timeOfDay(Int)
    case date(SettingsDate)
    case height(Int)
    case text(String)
    case press
    /// An item of a list to a new place, from 0, counted within that list.
    case move(item: Int, to: Int)
    case delete(item: Int)
    /// The thing of an addable row joins the list.
    case add
    /// A menu item of the page: its number stands where a row's does.
    case menu

    /// The item of a list this change is about.
    public var item: Int? {
        switch self {
        case .move(let item, _), .delete(let item): item
        default: nil
        }
    }

    /// Whether it changes what stands in a list, and in which order.
    public var changesList: Bool { item != nil || self == .add }
}

/// What the watch answered about its settings.
public enum SettingsEvent: Equatable, Sendable {
    /// What a page holds now. `isHome`: the page asked for without an address.
    case page(SettingsPage, isHome: Bool)
    /// The watch did not give this page.
    case unavailable(SettingsAddress?)
    /// A change was answered, or was not answered in time: the page is how things stand. `leaves`: the watch wants
    /// this page left.
    case changed(SettingsPage, isHome: Bool, message: SettingsMessage?, leaves: Bool)
    /// Values changed on the watch: ask for those of the open page again.
    case valuesChanged
    /// The link was lost while this page was asked for.
    case lost(page: Int)
    /// An answer exactly as it came, for the report.
    case answer(page: Int, isValues: Bool, bytes: [UInt8])
}

extension SettingsRow {
    mutating func apply(_ change: SettingsChange) {
        switch (control, change) {
        case (.toggle(_, let confirmation), .toggle(let isOn)):
            control = .toggle(isOn: isOn, confirmation: confirmation)
        case (.choice(var choices), .choose(let index)) where choices.options.indices.contains(index):
            choices.selected = index
            control = .choice(choices)
            value = choices.options[index].title
        case (.wholeNumber(var number), .wholeNumber(let new)):
            number.value = Double(new)
            (control, value) = (.wholeNumber(number), number.written(Double(new)))
        case (.decimal(var number), .decimal(let new)):
            number.value = new
            (control, value) = (.decimal(number), number.written(new))
        case (.duration(var span), .duration(let seconds)):
            span.seconds = seconds
            (control, value) = (.duration(span), SettingsSpan.written(seconds))
        case (.timeOfDay(_, let is24Hour), .timeOfDay(let seconds)):
            control = .timeOfDay(seconds: seconds, is24Hour: is24Hour)
            let (hour, minute) = (seconds / 3600 % 24, seconds / 60 % 60)
            value = is24Hour ? "\(SettingsSpan.two(hour)):\(SettingsSpan.two(minute))"
                : "\((hour + 11) % 12 + 1):\(SettingsSpan.two(minute)) \(hour < 12 ? "AM" : "PM")"
        case (.date(_, let earliest, let latest), .date(let date)):
            control = .date(date, earliest: earliest, latest: latest)
            value = "\(date.month)/\(date.day)/\(date.year)"
        case (.height(_, let isImperial), .height(let new)):
            control = .height(new, isImperial: isImperial)
            value = isImperial ? "\(new / 12)' \(new % 12)\"" : "\(new) cm"
        case (.text(var field), .text(let new)):
            field.text = new
            (control, value) = (.text(field), new)
        case (.list(var list), .move(let item, let place)):
            guard let from = list.items.firstIndex(where: { $0.id == item }) else { return }
            let moved = list.items.remove(at: from)
            list.items.insert(moved, at: min(max(place, 0), list.items.count))
            control = .list(list)
        case (.list(var list), .delete(let item)):
            list.items.removeAll { $0.id == item }
            control = .list(list)
        default:
            break
        }
    }
}
