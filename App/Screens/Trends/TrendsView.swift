import ScreenData
import SwiftUI

/// A measure to unfold, and the month it was seen in.
struct TrendOpening: Hashable {
    var measure: TrendMeasure
    var month: Int
}

/// Every measure against its own usual, month by month. A pale lane runs down the page: what lies in it is as always, what
/// has left it says by how much. A row unfolds into its line.
struct TrendsView: View {
    var book: Book
    var open: (TrendOpening) -> Void
    @State private var history: TrendHistory?
    @State private var isRead = false
    /// The month turned back to; nil is now.
    @State private var turned: Int?
    @Namespace private var zoom

    var body: some View {
        ScrollView {
            if let history {
                TrendMonths(history: history, words: book.words, zoom: zoom, turned: $turned, open: open)
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 32)
            } else if isRead {
                Text("No data").font(.head(20)).foregroundStyle(Color.ink2).frame(maxWidth: .infinity).padding(.top, 180)
            }
        }
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle("Trends")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if turned != nil {
                ToolbarItem(placement: .topBarTrailing) { Button("Now") { turned = nil } }
            }
        }
        .navigationDestination(for: TrendOpening.self) { opening in
            if let history, let course = history.courses.first(where: { $0.measure == opening.measure }) {
                TrendView(book: book, history: history, course: course, month: opening.month)
                    .navigationTransition(.zoom(sourceID: opening.measure, in: zoom))
            }
        }
        .task(id: book.edition) { await load() }
        .settles("trends", "trendsheld", when: history != nil)
    }

    private func load() async {
        let now: Double = book.now, isFirst: Bool = !isRead
        history = await book.read { try $0.trendHistory(now: now) } ?? nil
        isRead = true
        guard let history else { return turned = nil }
        if let month = turned, month >= history.months.count - 1 { turned = nil }
        guard isFirst else { return }
        if Show.asked.page == "trendsheld" { turned = max(history.months.count - 11, 0) }
        if Show.asked.page == "trendsopen" { open(TrendOpening(measure: .restingHeart, month: history.months.count - 1)) }
    }
}

/// The page once its data is there. Only this is made again while a finger moves through the months.
private struct TrendMonths: View {
    var history: TrendHistory
    var words: Words
    var zoom: Namespace.ID
    @Binding var turned: Int?
    var open: (TrendOpening) -> Void
    @State private var width: CGFloat = 343
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let last: Int = history.months.count - 1, month: Int = turned ?? last
        // Large text gives every row's track a line of its own.
        let isStacked: Bool = textSize > .xLarge
        let track: CGFloat = isStacked ? width : min(max(width - 212, 108), 180)
        VStack(alignment: .leading, spacing: 0) {
            Text(history.isShort ? words.dates(history.days) : words.title(of: month, in: history))
                .font(.head(33, like: .largeTitle)).tracking(-0.7).foregroundStyle(Color.ink).titleSize()
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            if !history.isShort {
                TrendStrip(history: history, words: words, month: month) { turned = $0 == last ? nil : $0 }
                    .padding(.top, 12)
            }
            VStack(spacing: isStacked ? 10 : 0) {
                ForEach(rows) { course in
                    let shown: TrendMark? = history.isShort
                        ? course.average(history.days).map { TrendMark(value: $0.value, lowest: $0.lowest) } : course.marks[month]
                    Button { open(TrendOpening(measure: course.measure, month: month)) } label: {
                        TrendRow(measure: course.measure, mark: shown, words: words, track: track, isStacked: isStacked,
                                 days: history.isShort ? course.stops(.day, months: history.months) : nil)
                    }
                    .buttonStyle(PressStyle())
                    .matchedTransitionSource(id: course.measure, in: zoom)
                }
            }
            .padding(.top, isStacked || history.isShort ? 16 : 36)
            .background(alignment: .topTrailing) {
                if !isStacked, !history.isShort { TrendLane(track: track, isFaded: !hasUsual(month)) }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .sensoryFeedback(.selection, trigger: turned == nil) { $1 }
    }

    private var rows: [TrendCourse] {
        TrendMeasure.shown.compactMap { measure in history.courses.first { $0.measure == measure } }
    }

    private func hasUsual(_ month: Int) -> Bool { history.courses.contains { $0.marks[month]?.change != nil } }
}

/// The usual, one lane behind all rows, and what its sides mean.
private struct TrendLane: View {
    var track: CGFloat
    /// Nothing is known to compare this month with.
    var isFaded: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                Text("Lower").frame(maxWidth: .infinity, alignment: .leading)
                Text("Usual").foregroundStyle(Color.ink2).frame(width: TrendRow.lane)
                Text("Higher").frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.system(size: 12)).foregroundStyle(Color.ink3).lineLimit(1).fixedPlaceSize()
            .frame(width: track, height: 28, alignment: .bottom)
            RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.raised).frame(width: TrendRow.lane)
        }
        .padding(.trailing, TrendRow.value)
        .opacity(isFaded ? 0 : 1).animation(.easeInOut(duration: 0.15), value: isFaded)
        .accessibilityHidden(true)
    }
}
