import ScreenData
import SwiftUI

/// How much of a measure is open.
private enum TrendSpan: CaseIterable {
    case month, half, year, all

    var title: String {
        switch self {
        case .month: "Month"
        case .half: "6 months"
        case .year: "Year"
        case .all: "All"
        }
    }

    func count(of months: Int) -> Int {
        switch self {
        case .month: 1
        case .half: 6
        case .year: 12
        case .all: months
        }
    }
}

/// One measure unfolded: its line over a month, half a year, a year or all of them, what it was made of, and the same
/// stretch before.
struct TrendView: View {
    var book: Book
    var history: TrendHistory
    var course: TrendCourse
    @State private var span = TrendSpan.month
    /// The first month of the open stretch, between two months while a finger moves it.
    @State private var place: Double
    @State private var isMoving = false
    @State private var lines: TrendLines?
    /// The point under the finger.
    @State private var held: Int?
    /// Goes up with every tap on a point, which stays for a moment.
    @State private var taps = 0
    @State private var parts: [TrendPart] = []
    @State private var height: CGFloat = 700
    @State private var width: CGFloat = 343
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.dynamicTypeSize) private var textSize

    init(book: Book, history: TrendHistory, course: TrendCourse, month: Int) {
        (self.book, self.history, self.course) = (book, history, course)
        _place = State(initialValue: Double(min(month, history.months.count - 1)))
    }

    private var words: Words { book.words }
    private var measure: TrendMeasure { course.measure }
    private var count: Int { history.isShort ? history.months.count : span.count(of: history.months.count) }
    private var step: TrendStep { history.isShort ? .day : measure.step(count) }
    /// The nearest whole months.
    private var first: Int { history.isShort ? 0 : min(max(Int(place.rounded()), 0), history.months.count - count) }
    private var days: ClosedRange<Int> {
        history.months[first].days.lowerBound...history.months[first + count - 1].days.upperBound
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                head
                if !history.isShort, spans.count > 1 { switcher.padding(.top, 16) }
                if let lines {
                    graph(lines).frame(height: graphHeight).padding(.top, 18)
                    if !history.isShort, count < history.months.count {
                        TrendOverview(history: history, lines: lines, words: words, place: place, count: count, move: move, end: rest)
                            .padding(.top, 14)
                    }
                    TrendPartList(measure: measure, parts: parts, words: words).padding(.top, 18)
                    if !history.isShort {
                        TrendCompare(course: course, periods: history.periods(of: course, from: first, count: count),
                                     usual: count == 1 ? course.marks[first]?.usual : nil,
                                     titles: titles, words: words, width: width)
                    }
                    extremes(lines)
                } else {
                    Color.clear.frame(height: graphHeight)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 32)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle(measure.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .onAppear { Clicker.shared.wake() }
        .task(id: course.marks) { await load() }
        .task(id: isMoving ? nil : days) { await readParts() }
        .task(id: taps) {
            guard taps > 0, (try? await Task.sleep(for: .seconds(1.8))) != nil else { return }
            held = nil
        }
        .settles("trendsopen", when: lines != nil)
    }

    private func load() async {
        let (course, history) = (course, history)
        lines = await Task.detached { TrendLines(course, in: history) }.value
        held = nil
    }

    private func readParts() async {
        guard !isMoving, measure == .sleep || measure.isActivity else { return }
        let (course, days) = (course, days)
        let read: [TrendPart] = await book.read { try $0.trendParts(course, days: days) } ?? []
        guard !Task.isCancelled else { return }
        withAnimation(parts.isEmpty || reducesMotion ? nil : .settle) { parts = read }
    }

    // MARK: Head

    private var head: some View {
        let stop: TrendStop? = held.flatMap { lines?[step][$0] }
        let average = course.average(days)
        let value: Double? = stop?.value ?? average?.value, lowest: Double? = stop == nil ? average?.lowest : stop?.lowest
        let mark: TrendMark? = stop == nil && count == 1 && !history.isShort ? course.marks[first] : nil
        let caption: String = if let stop { name(stop) } else { "Average, \(stretch)" }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center, spacing: 12) {
                if let value {
                    words.text(value, lowest: lowest, of: measure, unit: .head(20, .medium))
                        .font(.head(40, like: .largeTitle)).tracking(-0.8)
                } else {
                    Text("No data").font(.head(40, like: .largeTitle)).tracking(-0.8).foregroundStyle(Color.ink3)
                }
                if let mark, mark.isReal, let change = mark.change {
                    TrendPill(text: words.difference(change, of: measure), tone: measure.tone)
                }
            }
            .monospacedDigit().foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(caption).font(.subheadline).foregroundStyle(Color.ink2)
        }
        .titleSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption)
        .accessibilityValue(value.map { words.spoken($0, lowest: lowest, of: measure) } ?? "No data")
    }

    /// "November 2025", "January 2025 to December 2025", "Dec 1 to Dec 22".
    private var stretch: String {
        if history.isShort { return words.dates(days) }
        return count == 1 ? words.title(of: first, in: history)
            : "\(words.name(of: first, in: history)) to \(words.name(of: first + count - 1, in: history))"
    }

    private func name(_ stop: TrendStop) -> String {
        let today: Int = book.today, last: Int = stop.days.upperBound
        if step == .month {
            return words.title(of: history.months.firstIndex { $0.days == stop.days } ?? 0, in: history)
        }
        // What counts by the week holds the seven days up to its own.
        let start: Int = measure.isActivity ? last - 6 : stop.days.lowerBound
        return start == last ? "\(words.shortWeekday(last)), \(words.longDate(last, today: today))"
            : "\(words.date(start)) to \(words.longDate(last, today: today))"
    }

    // MARK: Stretch

    /// The spans the history is longer than, and all of it.
    private var spans: [TrendSpan] {
        let months: Int = history.months.count
        return TrendSpan.allCases.filter { $0 == .all ? months > 1 : $0.count(of: months) < months }
    }

    private var switcher: some View {
        Picker("Range", selection: Binding { span } set: { choose($0) }) {
            ForEach(spans, id: \.self) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    private var motion: Animation { reducesMotion ? .easeInOut(duration: 0.15) : .settle }

    /// The newest month in sight stays.
    private func choose(_ next: TrendSpan) {
        let end: Double = place + Double(count), months: Int = history.months.count, wide: Int = next.count(of: months)
        withAnimation(motion) {
            held = nil
            span = next
            place = min(max(end - Double(wide), 0), Double(months - wide)).rounded()
        }
    }

    private func move(_ next: Double) {
        let before: Int = first
        if !isMoving { withAnimation(motion) { isMoving = true; held = nil } }
        place = next
        guard first != before else { return }
        let isEnd: Bool = first == 0 || first == history.months.count - count
        Clicker.shared.play(isEnd ? .end : history.months[first].isJanuary ? .mark : .step)
    }

    private func rest() { withAnimation(motion) { isMoving = false; place = place.rounded() } }

    // MARK: Graph

    private var graphHeight: CGFloat { min(max(height * (history.isShort ? 0.42 : 0.3), 190), history.isShort ? 380 : 262) }

    private func graph(_ lines: TrendLines) -> some View {
        let from: Double = history.isShort ? Double(days.lowerBound) - 0.5 : history.day(at: place)
        let to: Double = history.isShort ? Double(days.upperBound) + 0.5 : history.day(at: place + Double(count))
        // On the way through the years the scale holds still.
        let seen: ArraySlice<TrendStop> = isMoving ? lines[step][...] : lines.stops(step, from: from, to: to)
        let scale: ClosedRange<Double> = course.scale(seen, fromZero: measure.isBar)
        return ZStack {
            TrendGraph(lines: lines, months: history.months, words: words, from: from, to: to,
                       low: scale.lowerBound, high: scale.upperBound,
                       day: step == .day ? 1 : 0, week: step == .week ? 1 : 0, month: step == .month ? 1 : 0,
                       ticks: words.ticks(scale, of: measure, count: 4))
                // Without motion one stretch fades into the other.
                .id(reducesMotion ? span : .month).transition(.opacity)
        }
        .overlay {
            GeometryReader { space in
                let frame = TrendFrame(from: from, to: to, low: scale.lowerBound, high: scale.upperBound, size: space.size)
                if let held, lines[step].indices.contains(held), let value = lines[step][held].value {
                    let x: CGFloat = frame.x(lines[step][held].middle)
                    Rectangle().fill(Color.ink).frame(width: 2, height: frame.plot.height).offset(x: x - 1)
                    Circle().fill(measure.tone).frame(width: 12, height: 12).padding(3).background(Color.ground, in: .circle)
                        .offset(x: x - 9, y: frame.y(value) - 9)
                }
                Color.clear.contentShape(.rect)
                    .gesture(Scrub(move: { hold(nearest(frame.day(at: $0.x), in: lines), of: lines) }, end: { held = nil }))
                    .onTapGesture { hold(nearest(frame.day(at: $0.x), in: lines), of: lines, isTap: true) }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Graph")
        .accessibilityValue(held.map { spoken(lines[step][$0]) } ?? stretch)
        .accessibilityAdjustableAction { turn in
            guard let ends = known(lines) else { return }
            let next: Int = held.map { $0 + (turn == .increment ? 1 : -1) } ?? ends.upperBound
            held = min(max(next, ends.lowerBound), ends.upperBound)
        }
    }

    private func spoken(_ stop: TrendStop) -> String {
        "\(name(stop)), \(stop.value.map { words.spoken($0, lowest: stop.lowest, of: measure) } ?? "No data")"
    }

    /// The points in sight.
    private func known(_ lines: TrendLines) -> ClosedRange<Int>? {
        let seen: ArraySlice<TrendStop> = lines.stops(step, from: Double(days.lowerBound) - 0.5, to: Double(days.upperBound) + 0.5)
        return seen.isEmpty ? nil : seen.startIndex...seen.endIndex - 1
    }

    /// The point with a value closest to the finger.
    private func nearest(_ day: Double, in lines: TrendLines) -> Int? {
        known(lines)?.filter { lines[step][$0].value != nil }
            .min { abs(lines[step][$0].middle - day) < abs(lines[step][$1].middle - day) }
    }

    /// A click for each point, a harder one where a week, a month or a year begins.
    private func hold(_ index: Int?, of lines: TrendLines, isTap: Bool = false) {
        taps = isTap ? taps + 1 : 0
        guard let index, index != held, let ends = known(lines) else { return }
        held = index
        let start: Int = lines[step][index].days.lowerBound
        let isMark: Bool = switch step {
        case .day: Days.monday(start) == start
        case .week: Days.month(start + 6) >= start
        case .month: history.months.first { $0.days.contains(start) }?.isJanuary == true
        }
        Clicker.shared.play(index == ends.lowerBound || index == ends.upperBound ? .end : isMark ? .mark : .step)
    }

    // MARK: Beside it

    private var titles: (TrendPeriod.Kind) -> String {
        let (count, name) = (count, words.name(of: first, in: history))
        return { kind in
            switch kind {
            case .shown: count == 1 ? name : count == 6 ? "6 months" : "12 months"
            case .before: count == 1 ? "Month before" : count == 6 ? "6 months before" : "Year before"
            case .yearBefore: "Year before"
            case .year(let year): "\(year)"
            }
        }
    }

    @ViewBuilder
    private func extremes(_ lines: TrendLines) -> some View {
        if let ends = known(lines), ends.count > 1 {
            let known: [Int] = ends.filter { lines[step][$0].value != nil }
            let highest: Int? = known.max { (lines[step][$0].value ?? 0) < (lines[step][$1].value ?? 0) }
            let low: (Int) -> Double = { lines[step][$0].lowest ?? lines[step][$0].value ?? 0 }
            let lowest: Int? = known.min { low($0) < low($1) }
            if let highest, let lowest, highest != lowest || measure == .energy {
                VStack(spacing: 0) {
                    extreme("Highest", highest, lines[step][highest].value ?? 0, lines)
                    extreme("Lowest", lowest, low(lowest), lines)
                }
                .padding(.top, 18)
            }
        }
    }

    private func extreme(_ title: String, _ index: Int, _ value: Double, _ lines: TrendLines) -> some View {
        let figure = words.text(value, of: measure, unit: .caption).fontWeight(.semibold).monospacedDigit()
        let date = Text(name(lines[step][index])).font(.subheadline).foregroundStyle(Color.ink2)
        return Button { hold(index, of: lines, isTap: true) } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { Text(title); Spacer(minLength: 8); date; figure.frame(minWidth: TrendRow.value, alignment: .trailing) }
                    .lineLimit(1)
                VStack(alignment: .leading, spacing: 2) { Text(title); HStack(spacing: 10) { figure; date } }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
            }
            .font(.callout).foregroundStyle(Color.ink).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
    }
}
