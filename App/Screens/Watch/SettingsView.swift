import SwiftUI
import WatchLink

// The views of this file are cut small and their types written out: in one piece Apple's compiler gives up on them.

/// One page of the watch's settings, drawn from what the watch sent. The names and their order are the watch's.
struct SettingsView: View {
    var book: Book
    var address: SettingsAddress
    /// The name of the row that led here, until the page has its own.
    var title: String
    var open: (SettingsAddress, String) -> Void
    var choose: (_ page: Int, _ row: Int) -> Void

    @State private var answer: String?
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let model: SettingsModel = book.settings
        let page: SettingsPage? = model.page(address.page)
        let shown: String = heading(of: page)
        let waits: [Bool] = [book.watch.isConnected, model.isLoaded]
        shape(page)
            .fadesUnderBar()
            .background { Ground() }
            .modifier(SettingsBar(items: page?.links ?? [], open: open))
            .navigationTitle(shown)
            .navigationBarTitleDisplayMode(.inline)
            .modifier(Answer(text: $answer))
            .task(id: waits) { ask() }
            .onAppear { model.appeared(address.page) }
            .onDisappear { model.disappeared(address.page) }
            .onChange(of: model.leaving, initial: true) { leave() }
            .settles("settings", "reorder", "remove", "controls", when: page != nil)
    }

    /// A page with things to put in order is a list of the system's; all others are cards.
    @ViewBuilder
    private func shape(_ page: SettingsPage?) -> some View {
        if let page, page.hasList {
            SettingsListPage(book: book, page: page, open: open, choose: chooser, answer: $answer)
        } else {
            ScrollView { content(page) }
                .modifier(SettingsSearch(isOffered: page.map { $0.rows.count >= 25 } ?? false, text: $search))
        }
    }

    /// The rows that fit what is searched for; without a word all, with their headings.
    private func found(_ rows: [SettingsRow]) -> [SettingsRow] {
        guard !search.isEmpty else { return rows }
        return rows.filter { $0.control != .header && $0.title.localizedStandardContains(search) }
    }

    private var chooser: (Int) -> Void {
        let number: Int = address.page
        return { choose(number, $0) }
    }

    private func heading(of page: SettingsPage?) -> String {
        if let page, !page.title.isEmpty { return page.title }
        return title
    }

    private func ask() {
        if book.watch.isConnected { book.settings.open(address) }
    }

    /// The watch wants this page left.
    private func leave() {
        if book.settings.leaving == address.page { dismiss() }
    }

    private func content(_ page: SettingsPage?) -> some View {
        VStack(spacing: 0) {
            if let page {
                let rows: [SettingsRow] = found(page.rows)
                if !rows.isEmpty {
                    cards(rows)
                } else if !search.isEmpty {
                    note("No results")
                } else if let text: String = page.emptyText {
                    note(text)
                }
                if !page.actions.isEmpty { removals(page) }
            } else {
                waiting
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
    }

    private func cards(_ rows: [SettingsRow]) -> some View {
        SettingsRows(book: book, page: address.page, rows: rows, open: open, choose: chooser, answer: $answer) {
            EmptyView()
        }
    }

    private func removals(_ page: SettingsPage) -> some View {
        let items: [SettingsMenuItem] = page.actions
        return Card(inset: 16) {
            ForEach(items.indices, id: \.self) { index in removal(items[index]) }
        }
        .padding(.top, 24)
    }

    private func removal(_ item: SettingsMenuItem) -> SettingsRemoval {
        SettingsRemoval(book: book, page: address.page, item: item, answer: $answer)
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(Color.ink2).padding(.top, 60)
    }

    /// Instead of a page that has not come.
    @ViewBuilder
    private var waiting: some View {
        if !book.watch.isConnected {
            note("Not connected")
        } else if book.settings.failed.contains(address.page) {
            retry
        } else {
            spinner
        }
    }

    private var retry: some View {
        Button("Try again") { book.settings.open(address) }
            .font(.system(.body, weight: .semibold)).frame(minHeight: 60).padding(.top, 30)
    }

    private var spinner: some View {
        VStack(spacing: 12) {
            ProgressView()
            if book.watch.isSyncing { Text("Syncing").foregroundStyle(Color.ink2) }  // it goes first
        }
        .padding(.top, 60)
    }
}

/// A long page, like the hundred activities to add, can be searched.
private struct SettingsSearch: ViewModifier {
    var isOffered: Bool
    @Binding var text: String

    @ViewBuilder
    func body(content: Content) -> some View {
        if isOffered {
            content.searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
        } else {
            content
        }
    }
}

/// Rows of settings in cards, a card under each of the watch's headings, with everything a row can open.
struct SettingsRows<Last: View>: View {
    var book: Book
    var page: Int
    var rows: [SettingsRow]
    var open: (SettingsAddress, String) -> Void
    var choose: (Int) -> Void
    @Binding var answer: String?
    /// The app's own rows: at the end of the last card, or in a card of their own when a heading of the watch stands
    /// over that one.
    @ViewBuilder var last: Last

    /// The row whose value is picked on a sheet.
    @State private var picking: SettingsRow?
    /// The row whose value is typed.
    @State private var typing: SettingsRow?
    @State private var draft = ""
    @State private var asking: SettingsQuestion?

    private struct Block: Identifiable {
        var id: Int
        var title: String?
        var rows: [SettingsRow] = []
    }

    private var blocks: [Block] {
        var blocks: [Block] = [Block(id: 0)]
        for row in rows {
            if case .header = row.control {
                blocks.append(Block(id: row.id, title: row.title))
            } else {
                blocks[blocks.count - 1].rows.append(row)
            }
        }
        if blocks.count > 1 && blocks[0].rows.isEmpty { blocks.removeFirst() }
        return blocks
    }

    var body: some View {
        cards
            .buttonStyle(PressStyle())
            .modifier(SettingsAsks(book: book, page: page, asking: $asking))
            .modifier(SettingsTypes(book: book, page: page, typing: $typing, draft: $draft))
            .modifier(SettingsWheels(book: book, page: page, rows: rows, picking: $picking))
    }

    private var cards: some View {
        let all: [Block] = blocks
        let first: Int? = all.first?.id
        let end: Int? = all.last?.id
        let endsHeaded: Bool = all.last?.title != nil
        return VStack(spacing: 0) {
            ForEach(all) { block in
                section(block, isFirst: block.id == first, isLast: block.id == end)
            }
            if endsHeaded && Last.self != EmptyView.self {
                Card(inset: 16) { last }.padding(.top, 12)
            }
        }
    }

    @ViewBuilder
    private func section(_ block: Block, isFirst: Bool, isLast: Bool) -> some View {
        if let title: String = block.title {
            heading(title, isFirst: isFirst)
        } else if !isFirst {
            Color.clear.frame(height: 12)
        }
        Card(inset: 16) {
            ForEach(block.rows) { row in line(row) }
            if isLast && block.title == nil { last }
        }
    }

    private func heading(_ title: String, isFirst: Bool) -> some View {
        var top: CGFloat = 20
        if isFirst { top = 0 }
        return Text(title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Color.ink2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.top, top).padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func line(_ row: SettingsRow) -> SettingsRowView {
        SettingsRowView(book: book, page: page, row: row, open: open, choose: choose, answer: $answer,
                        picking: $picking, typing: $typing, draft: $draft, asking: $asking)
    }
}

/// A change the watch wants confirmed first.
struct SettingsQuestion {
    var row: Int
    var change: SettingsChange
    var words: SettingsConfirmation
}

/// One row, as what it is.
struct SettingsRowView: View {
    var book: Book
    var page: Int
    var row: SettingsRow
    var open: (SettingsAddress, String) -> Void
    var choose: (Int) -> Void
    @Binding var answer: String?
    @Binding var picking: SettingsRow?
    @Binding var typing: SettingsRow?
    @Binding var draft: String
    @Binding var asking: SettingsQuestion?

    var body: some View {
        if row.isDisabled {
            SettingsLine(row: row).opacity(0.4)
        } else if !book.watch.isConnected {
            away
        } else {
            control
        }
    }

    /// Without the watch a row only says why it does nothing.
    private var away: some View {
        Button { answer = "Watch not connected" } label: { SettingsLine(row: row) }.opacity(0.5)
    }

    @ViewBuilder
    private var control: some View {
        switch row.control {
        case .header, .plain:
            SettingsLine(row: row)
        case .list:
            EmptyView()  // `SettingsListPage` draws it
        case .toggle(let isOn, let confirmation):
            switchLine(isOn, confirmation)
        case .choice(let choices):
            choiceLine(choices)
        case .link(let address):
            linkLine(address)
        case .wholeNumber(let number), .decimal(let number):
            numberLine(number)
        case .duration, .timeOfDay, .date, .height:
            pickedLine
        case .text(let field):
            textLine(field.text)
        case .action(let confirmation):
            actionLine(confirmation)
        case .addable(let item):
            addLine(item)
        }
    }

    private func switchLine(_ isOn: Bool, _ confirmation: SettingsConfirmation?) -> some View {
        let moved = Binding<Bool>(get: { isOn }, set: { change(.toggle($0), after: confirmation) })
        return Toggle(isOn: moved) { SettingsName(row: row) }
            .tint(Color.accent)
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60)
    }

    @ViewBuilder
    private func choiceLine(_ choices: SettingsChoices) -> some View {
        if choices.isLong {
            Button { choose(row.id) } label: { SettingsLine(row: row, mark: "chevron.right") }
        } else {
            menu(choices)
        }
    }

    private func menu(_ choices: SettingsChoices) -> some View {
        let selected: Int = choices.selected ?? -1
        let picked = Binding<Int>(get: { selected }, set: { pick($0, of: choices) })
        return Menu {
            options(choices, picked)
        } label: {
            SettingsLine(row: row, mark: "chevron.up.chevron.down")
        }
    }

    private func options(_ choices: SettingsChoices, _ picked: Binding<Int>) -> some View {
        Picker(row.title, selection: picked) {
            ForEach(choices.options.indices, id: \.self) { index in
                Text(choices.options[index].title).tag(index)
            }
        }
    }

    private func pick(_ index: Int, of choices: SettingsChoices) {
        change(.choose(index), after: choices.options[index].confirmation)
    }

    private func addLine(_ item: SettingsListItem) -> some View {
        Button { withAnimation { change(.add, after: nil) } } label: { SettingsAddLine(item: item) }
            .accessibilityLabel("Add \(item.title)")
    }

    private func linkLine(_ address: SettingsAddress) -> some View {
        Button { open(address, row.title) } label: { SettingsLine(row: row, mark: "chevron.right") }
    }

    private func numberLine(_ number: SettingsNumber) -> some View {
        Button {
            // Too many steps for a wheel: typed.
            if number.steps > 500 { write(number.plain) } else { picking = row }
        } label: {
            SettingsLine(row: row)
        }
    }

    private var pickedLine: some View {
        Button { picking = row } label: { SettingsLine(row: row) }
    }

    private func textLine(_ text: String) -> some View {
        Button { write(text) } label: { SettingsLine(row: row) }
    }

    private func actionLine(_ confirmation: SettingsConfirmation?) -> some View {
        var tint: Color = Color.accent
        if let confirmation, confirmation.isDestructive { tint = Color.bad }
        return Button { change(.press, after: confirmation) } label: { SettingsLine(row: row, tint: tint) }
    }

    private func write(_ text: String) {
        draft = text
        typing = row
    }

    private func change(_ change: SettingsChange, after confirmation: SettingsConfirmation?) {
        if let confirmation {
            asking = SettingsQuestion(row: row.id, change: change, words: confirmation)
        } else {
            book.settings.change(page: page, row: row.id, to: change)
        }
    }
}

/// The watch's question before a change, in its words.
struct SettingsAsks: ViewModifier {
    var book: Book
    var page: Int
    @Binding var asking: SettingsQuestion?

    func body(content: Content) -> some View {
        let isShown = Binding<Bool>(get: { asking != nil }, set: { if !$0 { asking = nil } })
        var title: String = ""
        if let words = asking?.words, let text = words.title { title = text }
        return content.alert(title, isPresented: isShown, presenting: asking) { question in
            buttons(question)
        } message: { question in
            message(question)
        }
    }

    @ViewBuilder
    private func buttons(_ question: SettingsQuestion) -> some View {
        let role: ButtonRole? = question.words.isDestructive ? .destructive : nil
        Button(question.words.yes, role: role) { confirm(question) }
        Button(question.words.no, role: .cancel) {}
    }

    @ViewBuilder
    private func message(_ question: SettingsQuestion) -> some View {
        if let text: String = question.words.text { Text(text) }
    }

    private func confirm(_ question: SettingsQuestion) {
        book.settings.change(page: page, row: question.row, to: question.change)
    }
}

/// A value or a text that is typed.
struct SettingsTypes: ViewModifier {
    var book: Book
    var page: Int
    @Binding var typing: SettingsRow?
    @Binding var draft: String

    func body(content: Content) -> some View {
        let isShown = Binding<Bool>(get: { typing != nil }, set: { if !$0 { typing = nil } })
        var title: String = ""
        if let typing { title = typing.title }
        return content.alert(title, isPresented: isShown, presenting: typing) { row in
            field(row)
        }
    }

    @ViewBuilder
    private func field(_ row: SettingsRow) -> some View {
        TextField(row.title, text: $draft).keyboardType(keyboard(row))
        Button("Cancel", role: .cancel) {}
        Button("Done") { typed(row) }
    }

    private func keyboard(_ row: SettingsRow) -> UIKeyboardType {
        switch row.control {
        case .text(let field): return keyboard(field.keyboard)
        case .decimal: return .decimalPad
        default: return .numberPad
        }
    }

    private func keyboard(_ kind: SettingsText.Keyboard) -> UIKeyboardType {
        switch kind {
        case .text: return .default
        case .wholeNumber: return .numberPad
        case .decimal: return .decimalPad
        }
    }

    private func typed(_ row: SettingsRow) {
        guard let new = change(of: row) else { return }
        book.settings.change(page: page, row: row.id, to: new)
    }

    private func change(of row: SettingsRow) -> SettingsChange? {
        if case .text(let field) = row.control { return .text(cut(draft, to: field.limit)) }
        let written: String = draft.replacingOccurrences(of: ",", with: ".")
        guard let number = Double(written) else { return nil }
        switch row.control {
        case .wholeNumber(let range): return .wholeNumber(Int(range.fitted(number).rounded()))
        case .decimal(let range): return .decimal(range.fitted(number))
        default: return nil
        }
    }

    private func cut(_ text: String, to limit: Int?) -> String {
        guard let limit else { return text }
        return String(text.prefix(limit))
    }
}

/// The sheet of wheels.
struct SettingsWheels: ViewModifier {
    var book: Book
    var page: Int
    var rows: [SettingsRow]
    @Binding var picking: SettingsRow?

    func body(content: Content) -> some View {
        content
            .sheet(item: $picking) { row in sheet(row) }
            .task { showAsked() }
    }

    private func sheet(_ row: SettingsRow) -> ValueSheet {
        ValueSheet(row: row) { change in book.settings.change(page: page, row: row.id, to: change) }
    }

    /// For the pictures: a wheel that is open.
    private func showAsked() {
        if Show.asked.page == "wheel" { picking = rows.first { $0.id == SampleSettings.duration } }
    }
}

private extension SettingsChoices {
    /// Long lists, and ones that say more than a name, have a page of their own.
    var isLong: Bool {
        if options.count > 6 || !closes { return true }
        return options.contains { $0.detail != nil }
    }
}

private extension SettingsNumber {
    var steps: Int {
        guard step > 0 else { return 0 }
        let count: Double = (most - least) / step
        return Int(count.rounded())
    }

    /// Within the range and no finer than the watch shows.
    func fitted(_ value: Double) -> Double {
        let scale: Double = pow(10.0, Double(digits))
        let within: Double = min(max(value, least), most)
        return (within * scale).rounded() / scale
    }

    /// The value as it is typed, without its unit.
    var plain: String {
        guard let value else { return "" }
        return value.formatted(.number.precision(.fractionLength(digits)).grouping(.never))
    }
}

/// A thing of a list: its symbol, when there is one, and its name.
struct SettingsThing: View {
    var item: SettingsListItem
    /// Others beside it have a symbol: the name stays in line with theirs.
    var isInColumn: Bool = true

    var body: some View {
        HStack(spacing: 12) {
            if isInColumn {
                Image(systemName: item.symbol ?? "circle").foregroundStyle(Color.ink2).frame(width: 28)
                    .opacity(item.symbol == nil ? 0 : 1).accessibilityHidden(true)
            }
            Text(item.title).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Something that can join the list: the system's plus, then the thing.
private struct SettingsAddLine: View {
    var item: SettingsListItem

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus.circle.fill").font(.title3).foregroundStyle(Color.white, Color.green)
            SettingsThing(item: item)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 48)
        .contentShape(.rect)
    }
}

/// The name of a row.
private struct SettingsName: View {
    var row: SettingsRow
    var tint: Color = Color.ink

    var body: some View {
        Text(row.title).font(.body).foregroundStyle(tint).fixedSize(horizontal: false, vertical: true)
    }
}

/// A row with its value at the right, below the name when both do not fit.
struct SettingsLine: View {
    var row: SettingsRow
    var mark: String?
    var tint: Color = Color.ink

    var body: some View {
        HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                wide
                tall
            }
            if let mark { chevron(mark) }
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var text: String {
        guard let text = row.value else { return "" }
        return text
    }

    private var value: some View {
        Text(text).foregroundStyle(Color.ink2)
    }

    private var wide: some View {
        HStack(spacing: 12) {
            SettingsName(row: row, tint: tint).lineLimit(1)
            Spacer(minLength: 0)
            value.lineLimit(1)
        }
    }

    private var tall: some View {
        VStack(alignment: .leading, spacing: 2) {
            SettingsName(row: row, tint: tint)
            if !text.isEmpty { value }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chevron(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink3)
            .accessibilityHidden(true)
    }
}

/// The page of a long choice: one check that moves.
struct ChoicesView: View {
    var book: Book
    var page: Int
    var row: Int

    @State private var asking: Int?
    @State private var answer: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let shown: String = heading
        let selected: Int? = choices?.selected
        let isGone: Bool = choices == nil
        ScrollView {
            if let choices { list(choices) }
        }
        .fadesUnderBar()
        .background { Ground() }
        .navigationTitle(shown)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(Answer(text: $answer))
        .sensoryFeedback(.selection, trigger: selected)
        .onChange(of: isGone, initial: true) { if isGone { dismiss() } }  // the watch no longer has this choice
        .onAppear { book.settings.appeared(page) }
        .onDisappear { book.settings.disappeared(page) }
        .settles("choices", when: !isGone)
    }

    private var found: SettingsRow? { book.settings.page(page)?.row(row) }

    private var choices: SettingsChoices? {
        guard case .choice(let choices)? = found?.control else { return nil }
        return choices
    }

    private var heading: String {
        if let title: String = choices?.title { return title }
        if let title: String = found?.title { return title }
        return ""
    }

    private func list(_ choices: SettingsChoices) -> some View {
        Card(inset: 16) {
            ForEach(choices.options.indices, id: \.self) { index in line(index, of: choices) }
        }
        .buttonStyle(PressStyle())
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        .modifier(ChoiceAsks(options: choices.options, asking: $asking) { take($0, of: choices) })
    }

    private func line(_ index: Int, of choices: SettingsChoices) -> some View {
        let choice: SettingsChoice = choices.options[index]
        let isSelected: Bool = choices.selected == index
        var traits = AccessibilityTraits()
        if isSelected { traits = AccessibilityTraits.isSelected }
        return Button {
            tap(index, of: choices)
        } label: {
            ChoiceLine(choice: choice, isSelected: isSelected)
        }
        .accessibilityAddTraits(traits)
    }

    private func tap(_ index: Int, of choices: SettingsChoices) {
        if !book.watch.isConnected {
            answer = "Watch not connected"
        } else if choices.options[index].confirmation != nil {
            asking = index
        } else {
            take(index, of: choices)
        }
    }

    private func take(_ index: Int, of choices: SettingsChoices) {
        book.settings.change(page: page, row: row, to: .choose(index))
        if choices.closes { dismiss() }
    }
}

private struct ChoiceLine: View {
    var choice: SettingsChoice
    var isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            names
            Spacer(minLength: 0)
            if isSelected { check }
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60)
        .contentShape(.rect)
    }

    private var names: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(choice.title).foregroundStyle(Color.ink)
            if let detail: String = choice.detail {
                Text(detail).font(.subheadline).foregroundStyle(Color.ink2)
            }
        }
    }

    private var check: some View {
        Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.accent)
    }
}

/// The watch's question before this choice, in its words.
private struct ChoiceAsks: ViewModifier {
    var options: [SettingsChoice]
    @Binding var asking: Int?
    var take: (Int) -> Void

    func body(content: Content) -> some View {
        let isShown = Binding<Bool>(get: { asking != nil }, set: { if !$0 { asking = nil } })
        var title: String = ""
        if let index = asking, let text = question(at: index)?.title { title = text }
        return content.alert(title, isPresented: isShown, presenting: asking) { index in
            buttons(index)
        } message: { index in
            message(index)
        }
    }

    private func question(at index: Int) -> SettingsConfirmation? {
        guard options.indices.contains(index) else { return nil }
        return options[index].confirmation
    }

    @ViewBuilder
    private func buttons(_ index: Int) -> some View {
        if let words = question(at: index) {
            let role: ButtonRole? = words.isDestructive ? .destructive : nil
            Button(words.yes, role: role) { take(index) }
            Button(words.no, role: .cancel) {}
        }
    }

    @ViewBuilder
    private func message(_ index: Int) -> some View {
        if let text: String = question(at: index)?.text { Text(text) }
    }
}
