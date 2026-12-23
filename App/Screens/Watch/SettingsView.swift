import SwiftUI
import WatchLink

/// One page of the watch's settings, drawn from what the watch sent. The names and their order are the watch's.
struct SettingsView: View {
    var book: Book
    var address: SettingsAddress
    /// The name of the row that led here, until the page has its own.
    var title: String
    var open: (SettingsAddress, String) -> Void
    var choose: (_ page: Int, _ row: Int) -> Void

    @State private var answer: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let model = book.settings
        let page = model.page(address.page)
        ScrollView {
            VStack(spacing: 0) {
                if let page, !page.rows.isEmpty {
                    SettingsRows(book: book, page: address.page, rows: page.rows, open: open,
                                 choose: { choose(address.page, $0) }, answer: $answer) {}
                } else if let text = page?.emptyText {
                    Text(text).foregroundStyle(Color.ink2).padding(.top, 60)
                } else if page == nil {
                    if !book.watch.isConnected {
                        Text("Not connected").foregroundStyle(Color.ink2).padding(.top, 60)
                    } else if model.failed.contains(address.page) {
                        Button("Try again") { model.open(address) }
                            .font(.system(.body, weight: .semibold)).frame(minHeight: 60).padding(.top, 30)
                    } else {
                        VStack(spacing: 12) {
                            ProgressView()
                            if book.watch.isSyncing { Text("Syncing").foregroundStyle(Color.ink2) }  // it goes first
                        }
                        .padding(.top, 60)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle(page.flatMap { $0.title.isEmpty ? nil : $0.title } ?? title)
        .navigationBarTitleDisplayMode(.inline)
        .modifier(Answer(text: $answer))
        .task(id: [book.watch.isConnected, model.isLoaded]) { if book.watch.isConnected { model.open(address) } }
        .onAppear { model.appeared(address.page) }
        .onDisappear { model.disappeared(address.page) }
        .onChange(of: model.leaving, initial: true) { if model.leaving == address.page { dismiss() } }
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
    @State private var asking: Question?

    private struct Question {
        var row: Int
        var change: SettingsChange
        var words: SettingsConfirmation
    }

    private struct Block: Identifiable {
        var id: Int
        var title: String?
        var rows: [SettingsRow] = []
    }

    private var blocks: [Block] {
        var blocks = [Block(id: 0)]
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
        let blocks = blocks
        VStack(spacing: 0) {
            ForEach(blocks) { block in
                if let title = block.title {
                    Text(title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Color.ink2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16).padding(.top, block.id == blocks.first?.id ? 0 : 20).padding(.bottom, 8)
                        .accessibilityAddTraits(.isHeader)
                } else if block.id != blocks.first?.id {
                    Color.clear.frame(height: 12)
                }
                Card(inset: 16) {
                    ForEach(block.rows) { row in line(row) }
                    if block.id == blocks.last?.id, block.title == nil { last }
                }
            }
            if blocks.last?.title != nil, Last.self != EmptyView.self {
                Card(inset: 16) { last }.padding(.top, 12)
            }
        }
        .buttonStyle(PressStyle())
        .alert(asking?.words.title ?? "", isPresented: isPresent($asking), presenting: asking) { question in
            Button(question.words.yes, role: question.words.isDestructive ? .destructive : nil) {
                book.settings.change(page: page, row: question.row, to: question.change)
            }
            Button(question.words.no, role: .cancel) {}
        } message: { question in
            Text(question.words.text)
        }
        .alert(typing?.title ?? "", isPresented: isPresent($typing), presenting: typing) { row in
            TextField(row.title, text: $draft).keyboardType(keyboard(row))
            Button("Cancel", role: .cancel) {}
            Button("Done") { typed(row) }
        }
        .sheet(item: $picking) { row in
            ValueSheet(row: row) { book.settings.change(page: page, row: row.id, to: $0) }
        }
        .task {
            // For the pictures: a wheel that is open.
            if Show.asked.page == "wheel" { picking = rows.first { $0.id == SampleSettings.duration } }
        }
    }

    private func isPresent<Value>(_ value: Binding<Value?>) -> Binding<Bool> {
        Binding { value.wrappedValue != nil } set: { if !$0 { value.wrappedValue = nil } }
    }

    private func change(_ row: SettingsRow, _ change: SettingsChange, after confirmation: SettingsConfirmation?) {
        if let confirmation {
            asking = Question(row: row.id, change: change, words: confirmation)
        } else {
            book.settings.change(page: page, row: row.id, to: change)
        }
    }

    @ViewBuilder
    private func line(_ row: SettingsRow) -> some View {
        if row.isDisabled {
            SettingsLine(row: row).opacity(0.4)
        } else if !book.watch.isConnected {
            Button { answer = "Watch not connected" } label: { SettingsLine(row: row) }.opacity(0.5)
        } else {
            switch row.control {
            case .header, .plain:
                SettingsLine(row: row)
            case .toggle(let isOn, let confirmation):
                Toggle(isOn: Binding { isOn } set: { change(row, .toggle($0), after: confirmation) }) {
                    SettingsName(row: row)
                }
                .tint(.accent).padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60)
            case .choice(let choices):
                if choices.isLong {
                    Button { choose(row.id) } label: { SettingsLine(row: row, mark: "chevron.right") }
                } else {
                    Menu {
                        Picker(row.title, selection: Binding { choices.selected ?? -1 } set: { index in
                            change(row, .choose(index), after: choices.options[index].confirmation)
                        }) {
                            ForEach(choices.options.indices, id: \.self) { Text(choices.options[$0].title).tag($0) }
                        }
                    } label: {
                        SettingsLine(row: row, mark: "chevron.up.chevron.down")
                    }
                }
            case .link(let address):
                Button { open(address, row.title) } label: { SettingsLine(row: row, mark: "chevron.right") }
            case .wholeNumber(let number), .decimal(let number):
                Button {
                    // Too many steps for a wheel: typed.
                    if number.steps > 500 { (draft, typing) = (number.plain, row) } else { picking = row }
                } label: { SettingsLine(row: row) }
            case .duration, .timeOfDay, .date, .height:
                Button { picking = row } label: { SettingsLine(row: row) }
            case .text(let field):
                Button { (draft, typing) = (field.text, row) } label: { SettingsLine(row: row) }
            case .action(let confirmation):
                Button { change(row, .press, after: confirmation) } label: {
                    SettingsLine(row: row, tint: confirmation?.isDestructive == true ? .bad : .accent)
                }
            }
        }
    }

    private func keyboard(_ row: SettingsRow) -> UIKeyboardType {
        switch row.control {
        case .text(let field):
            switch field.keyboard {
            case .text: .default
            case .wholeNumber: .numberPad
            case .decimal: .decimalPad
            }
        case .decimal: .decimalPad
        default: .numberPad
        }
    }

    private func typed(_ row: SettingsRow) {
        let number = Double(draft.replacingOccurrences(of: ",", with: "."))
        switch row.control {
        case .text(let field):
            let text = field.limit.map { String(draft.prefix($0)) } ?? draft
            book.settings.change(page: page, row: row.id, to: .text(text))
        case .wholeNumber(let range):
            guard let number else { return }
            book.settings.change(page: page, row: row.id, to: .wholeNumber(Int(range.fitted(number).rounded())))
        case .decimal(let range):
            guard let number else { return }
            book.settings.change(page: page, row: row.id, to: .decimal(range.fitted(number)))
        default:
            break
        }
    }
}

private extension SettingsChoices {
    /// Long lists, and ones that say more than a name, have a page of their own.
    var isLong: Bool { options.count > 6 || !closes || options.contains { $0.detail != nil } }
}

private extension SettingsNumber {
    var steps: Int { step > 0 ? Int(((most - least) / step).rounded()) : 0 }

    /// Within the range and no finer than the watch shows.
    func fitted(_ value: Double) -> Double {
        let scale = pow(10, Double(digits))
        return (min(max(value, least), most) * scale).rounded() / scale
    }

    /// The value as it is typed, without its unit.
    var plain: String {
        value.map { $0.formatted(.number.precision(.fractionLength(digits)).grouping(.never)) } ?? ""
    }
}

/// The name of a row.
private struct SettingsName: View {
    var row: SettingsRow
    var tint = Color.ink

    var body: some View {
        Text(row.title).font(.body).foregroundStyle(tint).fixedSize(horizontal: false, vertical: true)
    }
}

/// A row with its value at the right, below the name when both do not fit.
private struct SettingsLine: View {
    var row: SettingsRow
    var mark: String?
    var tint = Color.ink

    var body: some View {
        let value = Text(row.value ?? "").foregroundStyle(Color.ink2)
        HStack(spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    SettingsName(row: row, tint: tint).lineLimit(1)
                    Spacer(minLength: 0)
                    value.lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 2) {
                    SettingsName(row: row, tint: tint)
                    if row.value?.isEmpty == false { value }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let mark {
                Image(systemName: mark).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.ink3)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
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
        let found = book.settings.page(page)?.row(row)
        let choices: SettingsChoices? = if case .choice(let choices)? = found?.control { choices } else { nil }
        ScrollView {
            if let choices {
                Card(inset: 16) {
                    ForEach(choices.options.indices, id: \.self) { index in
                        let choice = choices.options[index]
                        Button {
                            guard book.watch.isConnected else { return answer = "Watch not connected" }
                            if choice.confirmation != nil { asking = index } else { take(index, choices) }
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(choice.title).foregroundStyle(Color.ink)
                                    if let detail = choice.detail {
                                        Text(detail).font(.subheadline).foregroundStyle(Color.ink2)
                                    }
                                }
                                Spacer(minLength: 0)
                                if choices.selected == index {
                                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.accent)
                                }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60)
                            .contentShape(.rect)
                        }
                        .accessibilityAddTraits(choices.selected == index ? .isSelected : [])
                    }
                }
                .buttonStyle(PressStyle())
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
                .alert(asking.flatMap { choices.options[$0].confirmation?.title } ?? "",
                       isPresented: Binding { asking != nil } set: { if !$0 { asking = nil } }, presenting: asking) { index in
                    if let words = choices.options[index].confirmation {
                        Button(words.yes, role: words.isDestructive ? .destructive : nil) { take(index, choices) }
                        Button(words.no, role: .cancel) {}
                    }
                } message: { index in
                    Text(choices.options[index].confirmation?.text ?? "")
                }
            }
        }
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle(choices?.title ?? found?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(Answer(text: $answer))
        .sensoryFeedback(.selection, trigger: choices?.selected)
        .onAppear { book.settings.appeared(page) }
        .onDisappear { book.settings.disappeared(page) }
    }

    private func take(_ index: Int, _ choices: SettingsChoices) {
        book.settings.change(page: page, row: row, to: .choose(index))
        if choices.closes { dismiss() }
    }
}
