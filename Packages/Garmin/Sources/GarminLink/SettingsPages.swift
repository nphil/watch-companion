import WatchLink

/// Turns a settings page of the watch and its values into rows the app can draw, and a change into the watch's fields.
/// Field numbers: see the package README.
enum SettingsPages {
    /// The page the settings start at.
    static let home = 36352

    /// The settings page of an app installed on the watch. **Never ask for one:** for an app installed by hand the
    /// watch crashes and restarts.
    static func isForbidden(_ page: Int) -> Bool { page & 0xFFFF == 142 }

    /// Pages with nothing in them for a phone without the maker's app, so no row leads there: Watch Face (a link into
    /// the store), Safety (to be set up in that app) and all of kind 147 ("No Settings"). Seen on the real watch.
    static func isBare(_ page: Int) -> Bool { page == 5 || page == 13 || page & 0xFFFF == 147 }

    /// The page that says which of the iPhone's notifications the watch shows, and the one above it, which a row of the
    /// first page opens: that row shows it.
    private static let notices = (page: 66, menu: 90)

    /// What a row can be, by the number the watch gives it.
    private enum Kind: Int {
        case text = 0, header = 1, toggle = 3, title = 4, titleAndValue = 5, action = 7, textInput = 16
        case emptyPage = 19, titleWithAction = 18, valueWithAction = 20, list = 15
    }

    /// The menu items the app knows, by the watch's number: one with a page behind it, and one that does something.
    private enum MenuKind: Int {
        case text = 4, ownAction = 7
    }

    /// Sync, remove this device and device priority: never shown, never sent. Removing would unpair the watch.
    private static let pairingItems: Set<Int> = [1, 2, 8]

    private enum Link: Int {
        case page = 0, choose = 1, duration = 2, time = 3, decimal = 4, wholeNumber = 5, onlyInMakersApp = 6
        case onWatchOnly = 7, typedNumber = 8, pageReadAnew = 9, date = 10, chooseSeveral = 11, store = 12
        case height = 13, anotherPage = 14, chooseAndConfirm = 15
    }

    /// Every row kind this code knows: drawn, or left out on purpose (gap, help, choose several, grid of faces,
    /// battery, slider).
    static let knownRowKinds: Set<Int> = [0, 1, 2, 3, 4, 5, 6, 7, 12, 13, 15, 16, 18, 19, 20, 21, 25, 26, 27]

    /// `values`: one entry for each row, by its number.
    static func page(_ definition: Fields, values: [Int: Fields]) -> SettingsPage {
        var rows: [SettingsRow] = []
        var emptyText: String?
        var explanation: String?
        // A bare row on a page whose list can lose things is one that can join it.
        let adds = definition.list(5).contains { $0.integer(2) == Kind.list.rawValue && $0[12]?.number(3) == 1 }
        for row in definition.list(5) {
            let id = row.integer(1) ?? 0
            let value = values[id]
            guard row.number(4) != 1, row.number(4) != 3, value?.number(2) != 1 else { continue }
            let title = text(row, 3) ?? ""
            guard let kind = Kind(rawValue: row.integer(2) ?? 0), !title.isEmpty || kind == .list else { continue }
            guard kind != .emptyPage else {
                emptyText = emptyText ?? title
                continue
            }
            if kind == .text, row[6]?.number(1) == 2 { explanation = explanation ?? title }
            var made = SettingsRow(id: id, title: title, value: value.flatMap { text($0[4], 1) },
                                   isDisabled: value?.number(2) == 2)
            if adds, kind == .titleWithAction, !row.has(9), !row.has(10) {
                made.control = .addable(addable(id, title, picture: row[18]))
            } else {
                guard complete(&made, kind: kind, row: row, value: value) else { continue }
            }
            rows.append(made)
        }
        var page = SettingsPage(number: definition.integer(1) ?? 0, title: text(definition, 4) ?? "", rows: rows)
            .withoutEmptyHeaders()
        if page.rows.isEmpty { page.emptyText = emptyText ?? explanation }
        if page.number == notices.page { page.summary = noticesShown(page, values: values) }
        let offered = menu(definition)
        if !offered.isEmpty { page.menu = offered }
        return page
    }

    /// The menu of a page, as far as the app offers it.
    private static func menu(_ definition: Fields) -> [SettingsMenuItem] {
        let page = definition.integer(1) ?? 0
        guard !isForbidden(page) else { return [] }
        let items = definition.list(6)
        // The watch hears only an item's number: one that a pairing item shares is left alone too.
        let taken = Set(items.filter { pairingItems.contains($0.integer(1) ?? 0) }.map { $0.integer(4) ?? 0 })
        return items.compactMap { menuItem($0, of: page) }.filter { !taken.contains($0.id) }
    }

    private static func menuItem(_ item: Fields, of page: Int) -> SettingsMenuItem? {
        guard let title = text(item, 3), let kind = MenuKind(rawValue: item.integer(1) ?? 0) else { return nil }
        let does: SettingsMenuItem.Does
        switch kind {
        case .text:
            guard let link = item[5], let address = opened(by: link) else { return nil }
            does = .open(address)
        case .ownAction:
            // Only what takes an activity off the watch's list: not on other pages, and not what deletes.
            let isActivity = page & 0xFFFF == 18 || page & 0xFFFF == 147
            guard isActivity, !item.has(5), item.number(6) != 1 else { return nil }
            does = .act(confirmation(item[9]))
        }
        return SettingsMenuItem(id: item.integer(4) ?? 0, title: title, does: does)
    }

    private static func opened(by link: Fields) -> SettingsAddress? {
        let kind = link.integer(1) ?? 0
        guard kind == Link.page.rawValue || kind == Link.pageReadAnew.rawValue, let page = link.integer(2),
              !isForbidden(page), !isBare(page) else { return nil }
        return SettingsAddress(page: page, token: link.data(10))
    }

    /// The question that chooses a menu item of the page, nil for one the app does not offer.
    static func press(_ item: Int, of definition: Fields) -> Fields? {
        let isOffered = menu(definition).contains { offered in
            if case .act = offered.does { offered.id == item } else { false }
        }
        guard isOffered else { return nil }
        let page = definition.integer(1) ?? 0
        return Fields().with(10, Fields().with(1, number(page)).with(2, number(item)))
    }

    /// The word of the switch when it is off, else what comes through in general use: "Calls, Texts, Apps".
    private static func noticesShown(_ page: SettingsPage, values: [Int: Fields]) -> String? {
        if case .toggle(isOn: false, _)? = page.row(0)?.control { return text(values[0]?[3], 2) }
        return page.row(1)?.value
    }

    /// Gives the row its control; false leaves the row out.
    private static func complete(_ made: inout SettingsRow, kind: Kind, row: Fields, value: Fields?) -> Bool {
        switch kind {
        case .header:
            made.control = .header
        case .toggle:
            made.control = .toggle(isOn: value?[3]?.number(1) == 1, confirmation: confirmation(row[8]?[1]))
        case .text:
            switch row[6]?.number(1) {
            case 2: return false  // an explanation
            case 4, 5, 6: made.control = .header
            default: break
            }
        case .textInput:
            let input = row[13]
            let keyboard: SettingsText.Keyboard = switch input?.number(2) {
            case 1: .wholeNumber
            case 2: .decimal
            default: .text
            }
            let shown = value?[7].flatMap { text($0, 1) }
            let toEdit = value?[7].flatMap { text($0, 2) }
            made.value = made.value ?? shown
            made.control = .text(SettingsText(toEdit ?? shown ?? "", limit: input?[1]?.integer(1), keyboard: keyboard))
        case .title, .titleAndValue, .action, .titleWithAction, .valueWithAction:
            if let action = row[10] {
                made.control = .action(confirmation(action[1]))
            } else if let link = row[9] {
                return complete(&made, link: link, value: value)
            } else {
                return made.value != nil
            }
        case .list:
            guard let list = row[12] else { return false }
            made.control = .list(self.list(list))
        case .emptyPage:
            return false
        }
        return true
    }

    /// Rows that can join a list are numbered 1000 above the items they become.
    private static func addable(_ row: Int, _ title: String, picture: Fields?) -> SettingsListItem {
        SettingsListItem(id: row - 1000, title: title, isRemovable: true, symbol: ControlSymbols.symbol(picture))
    }

    private static func list(_ fields: Fields) -> SettingsList {
        // unknown: what a list whose button says "add" (0) wants sent, so it gets no button. Nor whether an item's
        // field 5 is the switch for removing it: an item it says no about is not removed.
        let removes = fields.number(3) == 1
        let items = fields.list(5).enumerated().map { index, item in
            SettingsListItem(id: item.integer(1) ?? 0, title: text(item, 2) ?? "\(index + 1)",
                             isRemovable: removes && item.number(5) != 0, symbol: ControlSymbols.symbol(item[6]))
        }
        return SettingsList(items, confirmation: confirmation(fields[4]))
    }

    private static func complete(_ made: inout SettingsRow, link: Fields, value: Fields?) -> Bool {
        let current = value?[4]
        switch Link(rawValue: link.integer(1) ?? 0) {
        case .page, .pageReadAnew, .anotherPage:
            guard let page = link.integer(2), !isForbidden(page), !isBare(page) else { return false }
            made.control = .link(SettingsAddress(page: page, token: link.data(10)))
            if page == notices.menu { made.valuePage = SettingsAddress(page: notices.page) }
        case .choose, .chooseAndConfirm:
            guard let list = link[4] else { return false }
            let options = list.list(1).map { choice in
                SettingsChoice(text(choice, 3) ?? "", detail: text(choice, 4), confirmation: confirmation(choice[10]))
            }
            guard !options.isEmpty else { return false }
            var selected = current?[2]?.integer(1) ?? value?[8]?.integer(1)
            if let index = selected, !options.indices.contains(index) { selected = nil }
            made.value = made.value ?? selected.map { options[$0].title }
            made.control = .choice(SettingsChoices(options, selected: selected, title: text(list, 4),
                                                   closes: list.number(3) == 1))
        case .duration:
            let range = link[5], now = current?[3]
            made.value = made.value ?? now.flatMap { text($0, 2) }
            made.control = .duration(SettingsSpan(now?.integer(1), least: range?.integer(1) ?? 0,
                                                  most: range?.integer(2) ?? 86_399, step: range?.integer(3) ?? 1))
        case .time:
            let now = current?[4]
            made.value = made.value ?? now.flatMap { text($0, 2) }
            made.control = .timeOfDay(seconds: now?.integer(1), is24Hour: now?.number(3) == 1)
        case .decimal:
            let range = link[7], now = current?[5]
            made.value = made.value ?? now.flatMap { text($0, 2) }
            made.control = .decimal(SettingsNumber(now?.float(1), least: range?.float(1) ?? 0,
                                                   most: range?.float(2) ?? 100_000, step: range?.float(4) ?? 0.1,
                                                   digits: range?.integer(3) ?? 1, unit: now.flatMap { text($0, 4) }))
        case .wholeNumber, .typedNumber:
            let isTyped = link.number(1) == UInt64(Link.typedNumber.rawValue)
            let range = isTyped ? link[9] : link[8], now = current?[6]
            let (least, most) = isTyped ? (range?.integer(4), range?.integer(5)) : (range?.integer(1), range?.integer(2))
            made.value = made.value ?? now.flatMap { text($0, 2) }
            made.control = .wholeNumber(SettingsNumber(
                now?.integer(1).map(Double.init), least: Double(least ?? 0), most: Double(most ?? 65_535),
                step: Double((isTyped ? nil : range?.integer(3)) ?? 1), unit: now.flatMap { text($0, 4) }))
        case .date:
            let now = current?[8]
            made.value = made.value ?? now.flatMap { text($0, 1) }
            made.control = .date(date(now?[2]), earliest: date(now?[3]), latest: date(now?[4]))
        case .height:
            let now = current?[10]
            made.value = made.value ?? now.flatMap { text($0, 1) }
            made.control = .height(now?.integer(2), isImperial: now?.number(3) == 1)
        case .onWatchOnly:
            return made.value != nil  // only the watch changes it: a row without a value would do nothing
        case .onlyInMakersApp, .chooseSeveral, .store, nil:
            return false
        }
        return true
    }

    /// Adds a change of one row to the question that names the page and row. Nil when it does not fit the row.
    static func change(_ change: SettingsChange, of row: SettingsRow, to question: Fields) -> Fields? {
        switch (row.control, change) {
        case (.toggle, .toggle(let isOn)):
            return question.with(3, Fields().with(1, isOn ? 1 : 0))
        case (.choice(let choices), .choose(let index)) where choices.options.indices.contains(index):
            return question.with(4, Fields().with(1, UInt64(index)))
        case (.duration, .duration(let seconds)):
            return question.with(5, Fields().with(1, number(seconds)))
        case (.timeOfDay, .timeOfDay(let seconds)):
            return question.with(6, Fields().with(1, number(seconds)))
        case (.decimal, .decimal(let value)):
            return question.with(7, Fields().with(1, float: Float(value)))
        case (.wholeNumber, .wholeNumber(let value)):
            return question.with(8, Fields().with(1, number(value)))
        case (.date, .date(let date)):
            let day = Fields().with(1, number(date.month)).with(2, number(date.day)).with(3, number(date.year))
            return question.with(12, Fields().with(1, day))
        case (.text(let field), .text(let new)):
            let text: Fields? = switch field.keyboard {
            case .text: Fields().with(1, new)
            case .wholeNumber: Int(new).map { Fields().with(2, number($0)) }
            case .decimal: Float(new.replacing(",", with: ".")).map { Fields().with(3, float: $0) }
            }
            return text.map { question.with(14, $0) }
        case (.height(_, let isImperial), .height(let value)):
            return question.with(15, Fields().with(1, number(value)).with(2, isImperial ? 1 : 0))
        case (.list(let list), .move(let item, let place))
            where list.items.indices.contains(place) && list.items.contains(where: { $0.id == item }):
            return question.with(11, Fields().with(1, number(place)))
        case (.list(let list), .delete(let item))
            where list.items.contains(where: { $0.id == item && $0.isRemovable }):
            return question.with(11, Fields().with(2, 1))
        case (.addable, .add), (.action, .press):
            return question
        default:
            return nil
        }
    }

    /// The watch's own words about a change, if it sent any.
    static func message(_ fields: Fields?) -> SettingsMessage? {
        guard let fields else { return nil }
        let message = SettingsMessage(title: text(fields, 1), text: text(fields, 2), button: text(fields, 3))
        return message.title == nil && message.text == nil ? nil : message
    }

    private static func confirmation(_ fields: Fields?) -> SettingsConfirmation? {
        guard let fields else { return nil }
        let (title, body) = (text(fields, 1), text(fields, 2))
        guard title != nil || body != nil else { return nil }
        return SettingsConfirmation(title: title, text: body, yes: text(fields, 3) ?? "OK",
                                    no: text(fields, 4) ?? "Cancel", isDestructive: fields.number(5) == 1)
    }

    /// Text is a message of its own everywhere: 1 a handle, 2 the words, ready to show.
    private static func text(_ fields: Fields?, _ number: Int) -> String? {
        fields?[number]?.text(2).flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func date(_ fields: Fields?) -> SettingsDate? {
        guard let fields, let month = fields.integer(1), let day = fields.integer(2), let year = fields.integer(3)
        else { return nil }
        return SettingsDate(year: year, month: month, day: day)
    }

    private static func number(_ value: Int) -> UInt64 { UInt64(truncatingIfNeeded: value) }
}
