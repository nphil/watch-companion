import SwiftUI
import WatchLink

// The views of this file are cut small and their types written out: in one piece Apple's compiler gives up on them.

extension SettingsPage {
    var hasList: Bool { rows.contains { if case .list = $0.control { true } else { false } } }
}

/// A page with things to put in order: the system's list, its handles there at once. A list stands under its title, the
/// page's other rows between them. What a list whose button adds would need is unknown: it has no button.
struct SettingsListPage: View {
    var book: Book
    var page: SettingsPage
    var open: (SettingsAddress, String) -> Void
    var choose: (Int) -> Void
    @Binding var answer: String?

    @State private var picking: SettingsRow?
    @State private var typing: SettingsRow?
    @State private var draft = ""
    @State private var asking: SettingsQuestion?
    @State private var removing: Removal?

    /// A removal the watch wants confirmed first.
    private struct Removal {
        var row: Int
        var item: Int
        var words: SettingsConfirmation
    }

    /// One list, or rows that stand together.
    private struct Part: Identifiable {
        var id: Int
        var title: String = ""
        var list: SettingsList?
        var rows: [SettingsRow] = []
    }

    private var parts: [Part] {
        var parts: [Part] = []
        // One list needs no title of its own: the page's says what it holds.
        var lists: Int = 0
        for row in page.rows { if case .list = row.control { lists += 1 } }
        for row in page.rows {
            switch row.control {
            case .list(let list): parts.append(Part(id: row.id, title: lists > 1 ? row.title : "", list: list))
            case .header: parts.append(Part(id: row.id, title: row.title))
            default:
                if let last = parts.last, last.list == nil {
                    parts[parts.count - 1].rows.append(row)
                } else {
                    parts.append(Part(id: row.id, rows: [row]))
                }
            }
        }
        return parts
    }

    var body: some View {
        let isShown = Binding<Bool>(get: { removing != nil }, set: { if !$0 { removing = nil } })
        let title: String = removing?.words.title ?? ""
        return list
            .modifier(SettingsAsks(book: book, page: page.number, asking: $asking))
            .modifier(SettingsTypes(book: book, page: page.number, typing: $typing, draft: $draft))
            .modifier(SettingsWheels(book: book, page: page.number, rows: page.rows, picking: $picking))
            .alert(title, isPresented: isShown, presenting: removing) { removal in
                buttons(removal)
            } message: { removal in
                message(removal)
            }
    }

    @ViewBuilder
    private func buttons(_ removal: Removal) -> some View {
        Button(removal.words.yes, role: .destructive) { delete(removal.item, row: removal.row) }
        Button(removal.words.no, role: .cancel) {}
    }

    @ViewBuilder
    private func message(_ removal: Removal) -> some View {
        if let text: String = removal.words.text { Text(text) }
    }

    private var list: some View {
        List {
            ForEach(parts) { part in section(part) }
            if !page.actions.isEmpty { removals }
        }
        .buttonStyle(PressStyle())  // a row in a list being edited is pressed by its own button only
        .environment(\.editMode, .constant(.active))
        .scrollContentBackground(.hidden)
    }

    private var removals: some View {
        Section {
            ForEach(page.actions.indices, id: \.self) { index in
                removal(page.actions[index]).listRowInsets(EdgeInsets())
            }
        }
        .listRowBackground(Color.panel)
    }

    private func removal(_ item: SettingsMenuItem) -> SettingsRemoval {
        SettingsRemoval(book: book, page: page.number, item: item, answer: $answer)
    }

    private func section(_ part: Part) -> some View {
        Section {
            if let list: SettingsList = part.list {
                items(list, row: part.id)
            } else {
                ForEach(part.rows) { row in line(row).listRowInsets(EdgeInsets()) }
            }
        } header: {
            if !part.title.isEmpty { Text(part.title) }
        }
        .listRowBackground(Color.panel)
    }

    private func line(_ row: SettingsRow) -> SettingsRowView {
        SettingsRowView(book: book, page: page.number, row: row, open: open, choose: choose, answer: $answer,
                        picking: $picking, typing: $typing, draft: $draft, asking: $asking)
    }

    /// Without the watch there is nothing to drag or remove.
    private func items(_ list: SettingsList, row: Int) -> some View {
        let isAway: Bool = !book.watch.isConnected || page.row(row)?.isDisabled == true
        let isRemovable: Bool = list.items.contains { $0.isRemovable }
        var onDelete: ((IndexSet) -> Void)?
        if isRemovable { onDelete = { offsets in ask(offsets, of: list, row: row) } }
        let hasSymbols: Bool = list.items.contains { $0.symbol != nil }
        return ForEach(list.items) { item in
            // The system gives a row without a minus no room for one, which would put it out of line.
            SettingsThing(item: item, isInColumn: hasSymbols)
                .padding(.leading, isRemovable && !isAway && !item.isRemovable ? 40 : 0)
                .deleteDisabled(isAway || !item.isRemovable)
                .moveDisabled(isAway)
        }
        .onMove { from, to in move(from, to: to, of: list, row: row) }
        .onDelete(perform: onDelete)
    }

    /// The system counts the new place with the item still at its old one; the watch without it.
    private func move(_ from: IndexSet, to: Int, of list: SettingsList, row: Int) {
        guard let source: Int = from.first, list.items.indices.contains(source) else { return }
        var place: Int = to
        if to > source { place -= 1 }
        if place == source { return }
        let change = SettingsChange.move(item: list.items[source].id, to: place)
        book.settings.change(page: page.number, row: row, to: change)
    }

    private func ask(_ offsets: IndexSet, of list: SettingsList, row: Int) {
        guard let index: Int = offsets.first, list.items.indices.contains(index) else { return }
        let item: Int = list.items[index].id
        if let words: SettingsConfirmation = list.confirmation {
            removing = Removal(row: row, item: item, words: words)
        } else {
            delete(item, row: row)
        }
    }

    private func delete(_ item: Int, row: Int) {
        book.settings.change(page: page.number, row: row, to: .delete(item: item))
    }
}
