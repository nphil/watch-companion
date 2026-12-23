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

        package init(_ title: String, _ rows: [Row]) {
            (self.title, self.rows) = (title, rows)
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
    package var fates: [Int: Fate] = [:]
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
        return out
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
        }
    }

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
}
