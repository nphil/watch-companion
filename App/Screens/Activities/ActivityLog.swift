import ScreenData
import SwiftUI

/// Every activity: a year as a picture, then the list month by month.
struct ActivityLogView: View {
    var book: Book
    var zoom: Namespace.ID
    var open: (ActivityRow) -> Void
    var removed: () -> Void

    @State private var log: ActivityLog?
    @State private var shown = ActivityLog.Shown()
    @State private var search = Show.asked.page == "logsearch" ? "hike" : ""
    @State private var sport: Doing?
    @State private var doomed: ActivityRow?
    /// The year of the picture; nil for the newest.
    @State private var year: Int?

    var body: some View {
        content
            .background(Color.ground)
            .navigationTitle("All activities")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.visible, for: .navigationBar)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
            .task(id: book.edition) { await load() }
            .onChange(of: search) { filter() }
            .onChange(of: sport) { filter() }
            .settles("log", "logheld", "logsearch", when: log != nil)
            .sensoryFeedback(.selection, trigger: sport)
    }

    @ViewBuilder
    private var content: some View {
        if let log {
            if log.count == 0 {
                empty("No activities").frame(maxHeight: .infinity)
            } else {
                list(log)
            }
        } else {
            Color.clear
        }
    }

    private func empty(_ words: String) -> some View {
        Text(words).font(.head(20)).foregroundStyle(Color.ink2).frame(maxWidth: .infinity)
    }

    private func list(_ log: ActivityLog) -> some View {
        ScrollViewReader { proxy in
            List {
                if let picture {
                    YearPicture(years: shown.years, shown: picture, words: book.words, choose: { year = $0 },
                                jump: { jump(to: $0, proxy) })
                        .plain()
                }
                if log.sports.count > 1 { chips(log.sports).plain() }
                if shown.months.isEmpty { empty("No results").padding(.top, 80).plain() }
                ForEach(shown.months) { month in
                    Section {
                        ForEach(month.rows) { row in line(row) }
                    } header: {
                        header(month)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
        .confirmationDialog("Delete \(doomed?.title ?? "")?", isPresented: isAsking, titleVisibility: .visible,
                            presenting: doomed) { row in
            Button("Delete", role: .destructive) { delete(row) }
        }
    }

    /// The chosen year, or the nearest one that has something.
    private var picture: LogYear? {
        guard let year else { return shown.years.last }
        return shown.years.last { $0.id <= year } ?? shown.years.first
    }

    private func jump(to month: Int, _ proxy: ScrollViewProxy) {
        guard let first = shown.months.first(where: { $0.id == month })?.rows.first else { return }
        withAnimation(.settle) { proxy.scrollTo(first.id, anchor: .top) }
    }

    private var isAsking: Binding<Bool> {
        Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } })
    }

    private func chips(_ sports: [Doing]) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(sports, id: \.self) { kind in
                    let isOn: Bool = sport == kind
                    Button { sport = isOn ? nil : kind } label: { Chip(title: kind.kind, isOn: isOn) }
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            .buttonStyle(PressStyle()).padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden).padding(.horizontal, -16)
    }

    private func header(_ month: LogMonth) -> some View {
        let words = book.words
        let total: LogFigures = month.total
        let name = "\(words.monthNames[month.month]) \(month.year)"
        let figures: String = total.distance > 0
            ? "\(words.hours(total.time)), \(words.wholeDistance(total.distance))" : words.hours(total.time)
        return ViewThatFits(in: .horizontal) {
            HStack { Text(name); Spacer(minLength: 12); Text(figures) }
            VStack(alignment: .leading, spacing: 2) { Text(name); Text(figures) }
        }
        .font(.system(.footnote, weight: .semibold)).foregroundStyle(Color.ink2).monospacedDigit()
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }

    private func line(_ row: ActivityRow) -> some View {
        Button { open(row) } label: { EarlierRow(row: row, words: book.words, today: book.today) }
            .buttonStyle(PressStyle())
            .matchedTransitionSource(id: row.id, in: zoom)
            .listRowBackground(Color.clear)
            .listRowSeparatorTint(Color.hair)
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            .swipeActions(allowsFullSwipe: false) {
                Button("Delete") { doomed = row }.tint(.bad)
            }
    }

    private func load() async {
        let names = book.words.monthNames
        log = await book.read { try $0.activityLog(monthNames: names) } ?? ActivityLog.none
        filter()
    }

    private func filter() {
        shown = log?.shown(search: search, sport: sport) ?? ActivityLog.Shown()
    }

    private func delete(_ row: ActivityRow) {
        Task {
            _ = await book.read { try $0.remove(activity: row.id) }
            removed()
            await load()
        }
    }
}

private extension View {
    /// A row of the list that is not one of its lines.
    func plain() -> some View {
        listRowBackground(Color.clear).listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
    }
}
