import GarminLink

/// Made-up settings pages, built the way the watch builds its own: every kind of row the app draws or leaves out.
package struct PretendSettings: Sendable {
    package enum Content: Sendable {
        /// A text row; `style` 2 is an explanation, 4 to 6 are titles.
        case text(style: Int)
        case header, gap
        /// What an empty page says.
        case empty
        /// A title and nothing else.
        case plain
        /// A kind of row nobody knows.
        case unknown(kind: Int)
        case toggle(Bool, asks: Bool = false)
        /// A row that leads somewhere: `link` is the kind of the link.
        case page(Int, link: Int = 0, token: [UInt8]? = nil, value: String? = nil)
        /// `link` 1 chooses one, 15 chooses one and confirms.
        case choice([String], Int, link: Int = 1)
        case duration(Int, most: Int)
        case time(Int)
        case decimal(Float, least: Float, most: Float, step: Float)
        /// `typed`: a number typed in (link 8).
        case number(Int, least: Int, most: Int, step: Int, unit: String, typed: Bool = false)
        case date(year: Int, month: Int, day: Int)
        case height(Int, isImperial: Bool)
        case input(String, limit: Int, keyboard: Int)
        case action(asks: Bool)
        /// Items to put in order: `button` 0 adds, 1 removes, 2 is none.
        case list([ListItem], button: Int = 1, asks: Bool = false)
        /// A bare row that joins the list above with a tap; its number is 1000 above the item it becomes.
        case addable(picture: Int)
    }

    package struct ListItem: Sendable {
        package var number: Int
        package var title: String
        /// False: the watch says its button does not work on this one.
        package var works: Bool
        /// Its number among the watch's pictures of controls.
        package var picture: Int?

        package init(_ number: Int, _ title: String, works: Bool = true, picture: Int? = nil) {
            (self.number, self.title, self.works, self.picture) = (number, title, works, picture)
        }
    }

    /// An item of a page's menu: `kind` 4 leads to `link`, 7 is the page's own action, 1, 2 and 8 are about pairing.
    package struct MenuItem: Sendable {
        package var number: Int
        package var kind: Int
        package var title: String
        package var link: Int?
        package var destructive: Bool
        package var asks: Bool

        package init(_ number: Int, _ kind: Int, _ title: String, link: Int? = nil, destructive: Bool = false,
                     asks: Bool = false) {
            (self.number, self.kind, self.title) = (number, kind, title)
            (self.link, self.destructive, self.asks) = (link, destructive, asks)
        }
    }

    package struct Row: Sendable {
        package var number: Int
        package var title: String
        package var content: Content
        package var forWhom = 0
        /// 0 visible, 1 hidden, 2 disabled.
        package var state = 0

        package init(_ number: Int, _ title: String, _ content: Content, forWhom: Int = 0, state: Int = 0) {
            (self.number, self.title, self.content) = (number, title, content)
            (self.forWhom, self.state) = (forWhom, state)
        }
    }

    package struct Page: Sendable {
        package var title: String
        package var rows: [Row]
        package var menu: [MenuItem]

        package init(_ title: String, _ rows: [Row], menu: [MenuItem] = []) {
            (self.title, self.rows, self.menu) = (title, rows, menu)
        }
    }

    /// What happens when a row is changed; rows not named here just take the value.
    package enum Fate: Sendable {
        /// Refused, with a message of the watch.
        case refused
        /// Taken, and the whole page is to be read again: the row gets this title.
        case readAgain(newTitle: String)
        /// Taken, and the page is to be left.
        case leave
        /// No answer at all.
        case silent
    }

    package var pages: [Int: Page]
    /// By the number of a row, or of an item of a list.
    package var fates: [Int: Fate] = [:]
    /// What happens when a menu item is chosen; nil takes the activity off the list and leaves.
    package var menuFate: Fate?
    /// Pages that are never answered, and pages that make the watch restart, besides those of installed apps.
    package var silentOn: Set<Int> = []
    package var crashesOn: Set<Int> = []
    package var version = 1

    package static let home = 36352
    package static let system = 26
    package static let empty = 147
    /// The menu of messages, and the page under it that says which ones the watch shows.
    package static let alerts = 90, messages = 66
    /// The page of an installed app, which crashes the watch.
    package static let appPage = 0x85_008E
    /// The list of activities, the one to put it in order, and two activities.
    package static let activities = 1, order = 146, run = 0x1_0012, bike = 0x2_0012
    /// Which controls the watch's control menu holds, and which it could.
    package static let controls = 3

    package init() {
        pages = [
            Self.home: Page("Watch Settings", [
                Row(1, "Controls", .header),
                Row(2, "Sounds", .page(11, value: "Tones")),
                Row(3, "System", .page(Self.system)),
                Row(4, "Saved", .page(0x43_0000 + Self.empty)),
                Row(5, "Trial App", .page(Self.appPage)),
                Row(6, "Android Alerts", .page(12), forWhom: 1),
                Row(7, "Watch Menu", .page(13), forWhom: 3),
                Row(8, "", .gap),
                Row(9, "About these settings, at length.", .text(style: 2)),
                Row(10, "Watch Face", .page(14, link: 7, value: "Analog")),
                Row(19, "Reset", .page(0, link: 7)),
                Row(20, "Faces", .page(5)),
                Row(21, "Safety", .page(13)),
                Row(22, "Alerts", .page(Self.alerts)),
                Row(23, "About", .plain),
                Row(11, "Music", .page(15, link: 6)),
                Row(12, "More Apps", .page(16, link: 12)),
                Row(13, "Favorites", .page(17, link: 11)),
                Row(14, "Secret", .page(18), state: 1),
                Row(15, "Future", .unknown(kind: 99)),
                Row(16, "Gadgets", .header),
                Row(17, "Power Manager", .page(19, link: 9, token: [0x08, 0x07])),
                Row(18, "Nothing Here", .header),
            ]),
            11: Page("Sounds", [Row(1, "Key Tones", .toggle(true))]),
            19: Page("Power Manager", [Row(1, "Battery Saver", .toggle(false))]),
            Self.system: Page("System", [
                Row(1, "General", .header),
                Row(2, "Key Lock", .toggle(false)),
                Row(3, "Do Not Disturb", .toggle(true, asks: true)),
                Row(4, "Time Format", .choice(["12-Hour", "24-Hour", "UTC"], 0)),
                Row(5, "Language", .choice((1...12).map { "Language \($0)" }, 2)),
                Row(6, "Units", .choice(["Metric", "Statute"], 1, link: 15)),
                Row(7, "Weight", .decimal(70.5, least: 30, most: 250, step: 0.5), state: 1),
                Row(8, "Weight", .decimal(155.4, least: 66, most: 550, step: 0.1)),
                Row(9, "Max HR", .number(180, least: 100, most: 220, step: 1, unit: "bpm")),
                Row(10, "Steps Goal", .number(8000, least: 1000, most: 60_000, step: 500, unit: "", typed: true)),
                Row(11, "Timeout", .duration(90, most: 3600)),
                Row(12, "Sleep Time", .time(81_000)),
                Row(13, "Birth Date", .date(year: 2000, month: 2, day: 3)),
                Row(14, "Height", .height(180, isImperial: false)),
                Row(15, "Device Name", .input("Trail Watch", limit: 15, keyboard: 0)),
                Row(16, "Wheel Size", .input("2105", limit: 4, keyboard: 1)),
                Row(17, "Reset Data", .action(asks: true)),
                Row(18, "Calibrate", .action(asks: false)),
                Row(19, "Locked", .toggle(false), state: 2),
                Row(20, "Software", .text(style: 0)),
                Row(21, "Shortcuts", .text(style: 4)),
                Row(22, "Alarm Volume", .unknown(kind: 12)),
                Row(23, "Stubborn", .toggle(false)),
                Row(24, "Mode", .toggle(false)),
                Row(25, "Delete Page", .action(asks: false)),
            ]),
            Self.empty: Page("Activities", [Row(1, "No Settings", .empty)]),
            13: Page("Safety", [Row(1, "To be set up elsewhere.", .text(style: 2)), Row(2, "Contacts", .page(68), state: 1)]),
            Self.alerts: Page("Alerts", [Row(1, "Messages", .page(Self.messages))]),
            Self.messages: Page("Messages", [
                Row(0, "Status", .toggle(true)),
                Row(1, "General Use", .page(75, value: "Calls, Texts, Apps")),
            ]),
            Self.activities: Page("Activities and Apps", [
                Row(1, "Run", .page(Self.run, link: 9)),
                Row(2, "Bike", .page(Self.bike, link: 9)),
            ], menu: [MenuItem(0, 4, "Edit", link: Self.order)]),
            Self.order: Page("Reorder", [
                Row(1, "Favorites",
                    .list([ListItem(11, "Run"), ListItem(12, "Bike"), ListItem(13, "Swim")], asks: true)),
                Row(2, "", .list([ListItem(21, "Walk"), ListItem(22, "Hike", works: false)], button: 1)),
                Row(3, "More", .list([ListItem(31, "Row")], button: 0)),
            ]),
            Self.run: Page("Run", [Row(1, "GPS", .toggle(true))], menu: [
                MenuItem(0, 7, "Remove from List", asks: true),
                MenuItem(3, 2, "Remove Device", destructive: true),
                MenuItem(4, 1, "Sync"),
                MenuItem(5, 8, "Device Priority"),
                MenuItem(6, 7, "Delete from Device", destructive: true),
                MenuItem(7, 7, "Pair Again"),
                MenuItem(7, 2, "Remove Device"),
            ]),
            Self.bike: Page("Bike", [Row(1, "GPS", .toggle(false))], menu: [MenuItem(0, 7, "Remove from List")]),
            Self.controls: Page("Controls", [
                Row(0, "Language", .list([
                    ListItem(1014, "Timers", picture: 14), ListItem(1000, "Power Off", works: false, picture: 0),
                    ListItem(1011, "Torch", picture: 11), ListItem(1099, "Gizmo", picture: 99),
                ])),
                Row(1, "Available", .header),
                Row(2013, "Stopwatch", .addable(picture: 13)),
                Row(2019, "Compass", .addable(picture: 19)),
            ]),
        ]
        fates = [23: .refused, 24: .readAgain(newTitle: "Mode Two"), 25: .leave]
    }

    // MARK: As the watch sends them

    package static func words(_ text: String) -> Fields { Fields().with(1, "id").with(2, text) }

    private static let confirmation = Fields().with(1, words("Are you sure?")).with(2, words("This cannot be undone."))
        .with(3, words("Yes")).with(4, words("No")).with(5, 1)

    package func definition(of number: Int) -> Fields? {
        guard let page = pages[number] else { return nil }
        var out = Fields().with(1, UInt64(number)).with(2, 1).with(4, Self.words(page.title))
        for row in page.rows { out = out.with(5, definition(of: row)) }
        for item in page.menu { out = out.with(6, definition(of: item)) }
        return out
    }

    private func definition(of item: MenuItem) -> Fields {
        var out = Fields().with(1, UInt64(item.kind)).with(3, Self.words(item.title)).with(4, UInt64(item.number))
        if let link = item.link { out = out.with(5, Fields().with(1, 0).with(2, UInt64(link))) }
        if item.destructive { out = out.with(6, 1) }
        return item.asks ? out.with(9, Self.confirmation) : out
    }

    private func definition(of row: Row) -> Fields {
        var out = Fields().with(1, UInt64(row.number))
        if !row.title.isEmpty { out = out.with(3, Self.words(row.title)) }
        if row.forWhom != 0 { out = out.with(4, UInt64(row.forWhom)) }
        let (titleAndValue, action) = (UInt64(5), UInt64(7))
        func link(_ kind: Int, _ extra: (Fields) -> Fields = { $0 }) -> Fields {
            out.with(2, titleAndValue).with(9, extra(Fields().with(1, UInt64(kind))))
        }
        switch row.content {
        case .text(let style): return out.with(6, Fields().with(1, UInt64(style)))
        case .header: return out.with(2, 1)
        case .gap: return out.with(2, 2)
        case .empty: return out.with(2, 19)
        case .plain: return out.with(2, 4)
        case .unknown(let kind): return out.with(2, UInt64(kind))
        case .toggle(_, let asks):
            return out.with(2, 3).with(8, asks ? Fields().with(1, Self.confirmation) : Fields())
        case .page(let page, let kind, let token, _):
            return link(kind) {
                let out = $0.with(2, UInt64(page))
                return token.map { out.with(10, data: $0) } ?? out
            }
        case .choice(let options, _, let kind):
            var list = Fields()
            for (index, option) in options.enumerated() {
                var choice = Fields().with(3, Self.words(option))
                if kind == 15, index == 0 { choice = choice.with(10, Self.confirmation) }
                list = list.with(1, choice)
            }
            return link(kind) { $0.with(4, list.with(3, 1)) }
        case .duration(_, let most):
            return link(2) { $0.with(5, Fields().with(1, 0).with(2, UInt64(most)).with(3, 1)) }
        case .time: return link(3)
        case .decimal(_, let least, let most, let step):
            return link(4) {
                $0.with(7, Fields().with(1, float: least).with(2, float: most).with(3, 1).with(4, float: step))
            }
        case .number(_, let least, let most, let step, _, let typed):
            if typed {
                return link(8) {
                    $0.with(9, Fields().with(1, Fields().with(1, Self.words("Enter"))).with(4, UInt64(least))
                        .with(5, UInt64(most)))
                }
            }
            return link(5) { $0.with(8, Fields().with(1, UInt64(least)).with(2, UInt64(most)).with(3, UInt64(step))) }
        case .date: return link(10)
        case .height: return link(13)
        case .input(_, let limit, let keyboard):
            return out.with(2, 16).with(13, Fields().with(1, Fields().with(1, UInt64(limit))).with(2, UInt64(keyboard)))
        case .action(let asks):
            return out.with(2, action).with(10, asks ? Fields().with(1, Self.confirmation) : Fields())
        case .addable(let picture):
            return out.with(2, 18).with(11, 0).with(17, 33).with(18, Self.picture(picture))
        case .list(let items, let button, let asks):
            var list = Fields().with(1, 0).with(3, UInt64(button))
            if asks { list = list.with(4, Self.confirmation) }
            for item in items {
                var out = Fields().with(1, UInt64(item.number)).with(2, Self.words(item.title))
                if let picture = item.picture { out = out.with(6, Self.picture(picture)) }
                list = list.with(5, item.works ? out : out.with(5, 0))
            }
            return out.with(2, 15).with(12, list)
        }
    }

    private static func picture(_ number: Int) -> Fields { Fields().with(1, 4).with(2, UInt64(number)) }

    package func values(of number: Int) -> Fields? {
        guard let page = pages[number] else { return nil }
        var out = Fields().with(1, UInt64(number)).with(2, UInt64(version)).with(3, UInt64(version))
        for row in page.rows { out = out.with(4, value(of: row)) }
        return out
    }

    private func value(of row: Row) -> Fields {
        let out = Fields().with(1, UInt64(row.number)).with(2, UInt64(row.state))
        func shown(_ text: String, _ field: Int, _ extra: Fields) -> Fields {
            out.with(4, Fields().with(1, Self.words(text)).with(field, extra))
        }
        switch row.content {
        case .toggle(let isOn, _):
            return out.with(3, Fields().with(1, isOn ? 1 : 0).with(2, Self.words(isOn ? "On" : "Off")))
        case .page(_, _, _, let value):
            return value.map { out.with(4, Fields().with(1, Self.words($0))) } ?? out
        case .choice(let options, let selected, _):
            return shown(options[selected], 2, Fields().with(1, UInt64(selected)))
        case .duration(let seconds, _):
            let text = "\(seconds / 60):\(seconds % 60 < 10 ? "0" : "")\(seconds % 60)"
            return shown(text, 3, Fields().with(1, UInt64(seconds)))
        case .time(let seconds):
            let minutes = seconds / 60 % 60
            let text = "\(seconds / 3600):\(minutes < 10 ? "0" : "")\(minutes)"
            return shown(text, 4, Fields().with(1, UInt64(seconds)).with(3, 1))
        case .decimal(let number, _, _, _):
            return shown("\(number)", 5, Fields().with(1, float: number))
        case .number(let number, _, _, _, let unit, _):
            return shown("\(number)", 6, Fields().with(1, UInt64(number)).with(4, Self.words(unit)))
        case .date(let year, let month, let day):
            let date = { (year: Int) in Fields().with(1, UInt64(month)).with(2, UInt64(day)).with(3, UInt64(year)) }
            return shown("\(month)/\(day)/\(year)", 8,
                         Fields().with(2, date(year)).with(3, date(1920)).with(4, date(2020)))
        case .height(let value, let isImperial):
            return shown("\(value)", 10, Fields().with(2, UInt64(value)).with(3, isImperial ? 1 : 0))
        case .input(let text, _, _):
            return out.with(7, Fields().with(1, Self.words(text)).with(2, Self.words(text)))
        default:
            return out
        }
    }

    // MARK: A change

    /// The watch's reply to a change (field 6 of its settings message); nil when it gives none.
    mutating func change(_ ask: Fields) -> Fields? {
        if let order = ask[11] { return reorder(ask, order) }
        guard let number = ask.integer(1), let id = ask.integer(2),
              let index = pages[number]?.rows.firstIndex(where: { $0.number == id }),
              var row = pages[number]?.rows[index] else { return Fields().with(1, 1) }
        let message = Fields().with(1, Self.words("Not Now")).with(2, Self.words("The watch is busy."))
            .with(3, Self.words("OK"))
        switch fates[id] {
        case .silent: return nil
        case .refused: return Fields().with(1, 1).with(2, message)
        default: break
        }
        if case .addable(let picture) = row.content { return join(index, of: number, picture: picture) }
        switch row.content {
        case .toggle(_, let asks):
            row.content = .toggle(ask[3]?.number(1) == 1, asks: asks)
        case .choice(let options, _, let kind):
            if let selected = ask[4]?.integer(1) { row.content = .choice(options, selected, link: kind) }
        case .duration(_, let most):
            if let seconds = ask[5]?.integer(1) { row.content = .duration(seconds, most: most) }
        case .time:
            if let seconds = ask[6]?.integer(1) { row.content = .time(seconds) }
        case .decimal(_, let least, let most, let step):
            if let new = ask[7]?.float(1) { row.content = .decimal(Float(new), least: least, most: most, step: step) }
        case .number(_, let least, let most, let step, let unit, let typed):
            if let new = ask[8]?.integer(1) {
                row.content = .number(new, least: least, most: most, step: step, unit: unit, typed: typed)
            }
        case .date:
            if let date = ask[12]?[1], let month = date.integer(1), let day = date.integer(2),
               let year = date.integer(3) {
                row.content = .date(year: year, month: month, day: day)
            }
        case .height(_, let isImperial):
            if let new = ask[15]?.integer(1) { row.content = .height(new, isImperial: isImperial) }
        case .input(let old, let limit, let keyboard):
            let new = ask[14]?.text(1) ?? ask[14]?.integer(2).map(String.init) ?? old
            row.content = .input(new, limit: limit, keyboard: keyboard)
        default:
            break
        }
        var reply = Fields().with(1, 0)
        switch fates[id] {
        case .readAgain(let title): row.title = title; reply = reply.with(4, 1)
        case .leave: reply = reply.with(5, 1)
        default: break
        }
        pages[number]?.rows[index] = row
        version += 1
        return reply.with(3, values(of: number) ?? Fields())
    }

    /// A move or a removal in a list: the change names the item.
    private mutating func reorder(_ ask: Fields, _ order: Fields) -> Fields? {
        guard let number = ask.integer(1), let id = ask.integer(2), let page = pages[number] else {
            return Fields().with(1, 1)
        }
        switch fates[id] {
        case .silent: return nil
        case .refused: return Fields().with(1, 1)
        default: break
        }
        for (index, row) in page.rows.enumerated() {
            guard case .list(var items, let button, let asks) = row.content,
                  let from = items.firstIndex(where: { $0.number == id }) else { continue }
            let item = items.remove(at: from)
            if order.number(2) != 1 {
                guard let place = order.integer(1), place <= items.count else { return Fields().with(1, 1) }
                items.insert(item, at: place)
            }
            pages[number]?.rows[index].content = .list(items, button: button, asks: asks)
            if order.number(2) == 1, let picture = item.picture {
                pages[number]?.rows.append(Row(item.number + 1000, item.title, .addable(picture: picture)))
            }
            version += 1
            return Fields().with(1, 0).with(3, values(of: number) ?? Fields())
        }
        return Fields().with(1, 1)
    }

    /// A tap on a bare row: its thing joins the list above, at the end.
    private mutating func join(_ row: Int, of number: Int, picture: Int) -> Fields? {
        guard var rows = pages[number]?.rows else { return Fields().with(1, 1) }
        let added = rows.remove(at: row)
        for index in rows.indices.prefix(row).reversed() {
            guard case .list(var items, let button, let asks) = rows[index].content else { continue }
            items.append(ListItem(added.number - 1000, added.title, picture: picture))
            rows[index].content = .list(items, button: button, asks: asks)
            pages[number]?.rows = rows
            version += 1
            return Fields().with(1, 0).with(3, values(of: number) ?? Fields())
        }
        return Fields().with(1, 1)
    }

    /// The watch's reply to a menu item (field 11 of its settings message): the activity goes from the list that led
    /// to it and its page is to be left.
    mutating func press(_ ask: Fields) -> Fields? {
        guard let number = ask.integer(1) else { return Fields().with(1, 1) }
        switch menuFate {
        case .silent: return nil
        case .refused: return Fields().with(1, 2).with(2, Fields().with(1, Self.words("Not Now")))
        default: break
        }
        for key in pages.keys {
            pages[key]?.rows.removeAll { row in
                if case .page(number, _, _, _) = row.content { true } else { false }
            }
        }
        return Fields().with(1, 0).with(4, 1)
    }

    /// The items of a list as the watch holds them now, by their numbers.
    package func order(_ row: Int, of page: Int) -> [Int] {
        guard case .list(let items, _, _)? = pages[page]?.rows.first(where: { $0.number == row })?.content else {
            return []
        }
        return items.map(\.number)
    }
}
