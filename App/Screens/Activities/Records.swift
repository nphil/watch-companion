import ScreenData
import SwiftUI

/// What a person is proud of, by sport, then by day.
struct RecordsView: View {
    var book: Book
    var zoom: Namespace.ID
    var open: (ActivityRow, String) -> Void

    @State private var groups: [RecordGroup]?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if let groups {
                    if groups.isEmpty {
                        Text("No records").font(.head(20)).foregroundStyle(Color.ink2).padding(.top, 180)
                    }
                    ForEach(groups) { group in
                        SectionTitle(group.id)
                        Card(inset: 16) {
                            ForEach(group.records) { line($0) }
                        }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 24)
        }
        .background(Color.ground)
        .navigationTitle("Records")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: book.edition) { groups = await book.read { try $0.records() } ?? [] }
        .settles("records", when: groups != nil)
    }

    @ViewBuilder
    private func line(_ record: PersonalRecord) -> some View {
        if let activity = record.activity {
            Button { open(activity, record.id) } label: { content(record) }
                .buttonStyle(PressStyle())
                .matchedTransitionSource(id: record.id, in: zoom)
        } else {
            content(record)
        }
    }

    /// One line; the value and its date go below the label where they do not fit.
    private func content(_ record: PersonalRecord) -> some View {
        let words = book.words
        let isNew: Bool = record.isNew(today: book.today)
        let value = Text(words.value(record.value)).fontWeight(.semibold).monospacedDigit()
        let date = Text(words.recordDate(record.day, today: book.today)).font(.subheadline).foregroundStyle(Color.ink2)
        let label = HStack(spacing: 6) {
            Text(record.label)
            if isNew { Circle().fill(Color.sun).frame(width: 7, height: 7).accessibilityLabel("New") }
        }
        return HStack(spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { label.lineLimit(1); Spacer(minLength: 8); value.lineLimit(1); date.lineLimit(1) }
                VStack(alignment: .leading, spacing: 2) { label; HStack(spacing: 8) { value; date } }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // A day's value leads nowhere; its place keeps the columns in line.
            Chevron().opacity(record.activity == nil ? 0 : 1)
        }
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 52)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
