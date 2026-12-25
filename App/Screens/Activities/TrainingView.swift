import ScreenData
import SwiftUI

/// How ready the person is, how much was done and how fit that made them. Each part is there only with its values.
struct TrainingView: View {
    var book: Book
    @State private var page: TrainingPage?
    @State private var range = CourseRange.months

    var body: some View {
        let words = book.words
        ScrollView {
            VStack(spacing: 12) {
                if let page { cards(page, words) }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
        .defaultScrollAnchor(Show.asked.page == "training" && Show.asked.value == 1 ? .bottom : nil)
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle("Training").navigationBarTitleDisplayMode(.inline)
        .settles("training", when: page != nil)
        .task(id: book.edition) {
            let now = book.now
            page = await book.read { try $0.training(now: now) } ?? nil
        }
    }

    @ViewBuilder
    private func cards(_ page: TrainingPage, _ words: Words) -> some View {
        let today: Int = page.today
        // The switch stands on the first course, once there is more than the three months to choose from.
        let first: Int = min(page.readiness.first?.day ?? today, page.fitness?.course.first?.day ?? today)
        let ranges: Binding<CourseRange>? = first <= today - 92 ? $range : nil
        if !page.readiness.isEmpty {
            let shown = range.slice(page.readiness, today: today) { $0.day }
            ReadinessCards(readings: Array(shown), ranges: ranges, recovery: page.recovery, today: today, words: words)
        }
        // Said once: among the parts of today's readiness, or by itself.
        if let recovery = page.recovery, page.readiness.last?.day != today || page.readiness.last?.recovery == nil {
            RecoveryCard(recovery: recovery, words: words)
        }
        if let parts = page.parts { PartsRow(parts: parts, words: words) }
        if let load = page.load { LoadCard(load: load, words: words) }
        if let intensity = page.intensity { IntensityCard(intensity: intensity, today: today, words: words) }
        if let steps = page.steps {
            Figures(figures: [(words.number(Double(steps.reached)), "Goal days"),
                              (words.number(Double(steps.streak)), "Days in a row")])
        }
        if let fitness = page.fitness {
            let shown = range.slice(fitness.course, today: today) { $0.day }
            FitnessCard(fitness: fitness, course: Array(shown), ranges: page.readiness.isEmpty ? ranges : nil,
                        today: today, words: words)
        }
        if let races = page.races {
            let times: [(String, Int?)] = [("5 km", races.fiveKilometres), ("10 km", races.tenKilometres),
                                           ("Half", races.halfMarathon), ("Marathon", races.marathon)]
            Figures(figures: times.compactMap { name, seconds in seconds.map { (words.raceTime($0), name) } })
        }
    }
}

extension TrainingPage {
    /// What the row that opens the page says.
    func headline(_ words: Words) -> (title: String, value: String) {
        switch headline {
        case .readiness(let score): ("Readiness", words.number(Double(score)))
        case .recovery(let minutes): ("Recovery", words.left(minutes))
        case .load(let load): ("Training load", words.number(Double(load)))
        case .fitness(let value): ("VO2 max", words.number(value))
        case .intensity(let minutes): ("Intensity minutes", words.number(Double(minutes)))
        case nil: ("Training", "")
        }
    }
}

// MARK: Readiness

/// The score of the day under the finger, its course, and below what went into it.
private struct ReadinessCards: View {
    var readings: [TrainingPage.Reading]
    var ranges: Binding<CourseRange>?
    var recovery: TrainingPage.Recovery?
    var today: Int
    var words: Words
    @State private var held: Int?

    var body: some View {
        let shown: TrainingPage.Reading = readings[min(held ?? readings.count - 1, readings.count - 1)]
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Header(title: "Readiness", value: words.day(shown.day, today: today))
                Text(words.number(Double(shown.score))).font(.head(72, like: .largeTitle)).tracking(-2)
                    .monospacedDigit().foregroundStyle(Color.ink).fixedPlaceSize()
                    .accessibilityHidden(true)
                if let ranges { RangeSwitch(range: ranges).padding(.bottom, 14) }
                if readings.count > 1 {
                    DayGraph(days: readings.map(\.day), values: readings.map { Double($0.score) }, bounds: 0...100,
                             label: "Readiness", today: today, words: words, held: $held)
                        .frame(height: 120)
                    DayEnds(from: readings[0].day, to: readings[readings.count - 1].day, words: words)
                }
            }
            .padding(18).panel()
            parts(shown)
        }
        .onAppear { if Show.asked.page == "training" && Show.asked.value == 2 { held = readings.count * 2 / 3 } }
    }

    @ViewBuilder
    private func parts(_ reading: TrainingPage.Reading) -> some View {
        if reading.sleepScore != nil || reading.recovery != nil || reading.variability != nil {
            Card(inset: 16) {
                if let score = reading.sleepScore {
                    Part(title: "Sleep", value: words.number(Double(score))) { Meter(share: Double(score) / 100) }
                }
                if let minutes = reading.recovery {
                    // The watch's longest recovery is four days: a full bar means none is left.
                    let end: String = reading.day == today ? recovery.map { ", until \($0.until(words))" } ?? "" : ""
                    Part(title: "Recovery", value: minutes > 0 ? words.left(Double(minutes)) + end : "Done") {
                        Meter(share: 1 - Double(minutes) / 5760)
                    }
                }
                if let value = reading.variability {
                    Part(title: "HRV", value: "\(words.number(value)) ms") {
                        if let usual = reading.usual { Usual(value: value, usual: usual) }
                    }
                }
            }
        }
    }
}

/// A name, its value and a quiet bar under both.
private struct Part<Picture: View>: View {
    var title: String
    var value: String
    @ViewBuilder var picture: Picture

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack { Text(title); Spacer(minLength: 12); Text(value).fontWeight(.semibold) }
                VStack(alignment: .leading) { Text(title); Text(value).fontWeight(.semibold) }
            }
            .monospacedDigit().foregroundStyle(Color.ink)
            picture
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

private struct Meter: View {
    var share: Double

    var body: some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.faint)
                Capsule().fill(Color.accent).frame(width: min(max(share, 0.02), 1) * space.size.width)
            }
        }
        .frame(height: 6).accessibilityHidden(true)
    }
}

/// The person's usual range as a pale band and the value as a dot, as among the vitals.
private struct Usual: View {
    var value: Double
    var usual: ClosedRange<Double>

    var body: some View {
        GeometryReader { space in
            // Half a band's width of room on both sides, and more when the value is further out.
            let spread = max(usual.upperBound - usual.lowerBound, 4)
            let low = min(usual.lowerBound - spread / 2, value), high = max(usual.upperBound + spread / 2, value)
            let place: (Double) -> Double = { ($0 - low) / (high - low) * space.size.width }
            ZStack(alignment: .leading) {
                Capsule().fill(Color.faint).frame(height: 2)
                Capsule().fill(Color.energy.opacity(0.42))
                    .frame(width: max(place(usual.upperBound) - place(usual.lowerBound), 6), height: 8)
                    .offset(x: place(usual.lowerBound))
                Circle().fill(Color.ink).frame(width: 10, height: 10).padding(2.5).background(Color.panel, in: .circle)
                    .offset(x: place(value) - 7.5)
            }
            .frame(height: 16)
        }
        .frame(height: 16)
        .accessibilityLabel("Usual \(Int(usual.lowerBound)) to \(Int(usual.upperBound))")
    }
}

// MARK: Recovery, parts

extension TrainingPage.Recovery {
    /// "Thu 2 AM".
    fileprivate func until(_ words: Words) -> String {
        "\(words.shortWeekday(Clock.day(of: end))) \(words.hour(Int(Clock.ofDay(end) / 60)))"
    }
}

private struct RecoveryCard: View {
    var recovery: TrainingPage.Recovery
    var words: Words

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Header(title: "Recovery", value: words.left(recovery.left)).padding(.bottom, 18)
            GeometryReader { space in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.raised)
                    RoundedRectangle(cornerRadius: 4).fill(Color.accent).frame(width: max(recovery.share, 0) * space.size.width)
                }
                .clipShape(.rect(cornerRadius: 4))
            }
            .frame(height: 12).accessibilityHidden(true)
            Ends("Now", recovery.until(words))
        }
        .padding(18).panel()
        .accessibilityElement(children: .combine)
    }
}

/// Last night and the week's heart rate variability, side by side and without a total.
private struct PartsRow: View {
    var parts: TrainingPage.Parts
    var words: Words

    var body: some View {
        var figures: [(String, String)] = []
        if let score = parts.sleepScore { figures.append((words.number(Double(score)), "Sleep")) }
        if let value = parts.variability {
            let name = parts.usual.map { "HRV, usual \(words.number($0.lowerBound)) to \(words.number($0.upperBound))" } ?? "HRV"
            figures.append(("\(words.number(value)) ms", name))
        }
        return Figures(figures: figures)
    }
}

/// A few values side by side, two to a line.
private struct Figures: View {
    var figures: [(value: String, name: String)]

    var body: some View {
        if !figures.isEmpty {
            VStack(spacing: 16) {
                ForEach(Array(stride(from: 0, to: figures.count, by: 2)), id: \.self) { first in
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .top, spacing: 12) { pair(first) }
                        VStack(spacing: 16) { pair(first) }
                    }
                }
            }
            .padding(.vertical, 18).padding(.horizontal, 12).frame(maxWidth: .infinity).panel()
        }
    }

    @ViewBuilder
    private func pair(_ first: Int) -> some View {
        ForEach(first..<min(first + 2, figures.count), id: \.self) { index in
            NamedFigure(value: figures[index].value, name: figures[index].name)
        }
    }
}

// MARK: Load

private struct LoadCard: View {
    var load: TrainingPage.Load
    var words: Words
    @State private var held: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let value: String = held.map { load.weeks[$0].map { words.number(Double($0)) } ?? "None" }
                ?? words.number(Double(load.value))
            Header(title: held.map { "Week of \(words.date(load.start + 7 * $0))" } ?? "Training load", value: value)
                .padding(.bottom, 18)
            Bars(values: load.weeks, marked: held ?? load.weeks.count - 1, band: load.optimal, held: $held,
                 label: "Training load") { "Week of \(words.date(load.start + 7 * $0)), \(load.weeks[$0] ?? 0)" }
                .frame(height: 132)
            HStack {
                Text("8 weeks ago")
                Spacer()
                if load.optimal != nil {
                    RoundedRectangle(cornerRadius: 3).fill(Color.energy.opacity(0.42)).frame(width: 14, height: 10)
                    Text("Optimal")
                    Spacer()
                }
                Text("This week")
            }
            .modifier(Small())
            if load.chronic != nil || load.ratio != nil {
                HStack {
                    if let chronic = load.chronic { NamedFigure(value: words.number(Double(chronic)), name: "Long term") }
                    if let ratio = load.ratio { NamedFigure(value: words.number(ratio, places: 1), name: "Ratio") }
                }
                .padding(.top, 18)
            }
        }
        .padding(18).panel()
    }
}

// MARK: Intensity minutes

/// The week against its goal, day by day, and eight weeks to choose from.
private struct IntensityCard: View {
    var intensity: TrainingPage.Intensity
    var today: Int
    var words: Words
    @State private var day: Int?
    @State private var week: Int?

    var body: some View {
        let shown: TrainingPage.Intensity.Week = week.map { intensity.weeks[$0] } ?? intensity.this
        let title: String = day.map { words.weekday(shown.monday + $0) }
            ?? (week == nil ? "Intensity minutes" : "Week of \(words.date(shown.monday))")
        let value: String = day.map { words.number(Double(shown.days[$0] ?? 0)) }
            ?? "\(words.number(Double(shown.total ?? 0))) of \(words.number(Double(intensity.goal)))"
        VStack(alignment: .leading, spacing: 0) {
            Header(title: title, value: value).padding(.bottom, 18)
            let current: Int? = shown.monday == intensity.this.monday ? today - shown.monday : nil
            Bars(values: shown.days, marked: day ?? current, held: $day, label: title) {
                "\(words.weekday(shown.monday + $0)), \(shown.days[$0] ?? 0)"
            }
            .frame(height: 88)
            HStack(spacing: 8) {
                ForEach(0..<7, id: \.self) { index in
                    Text(words.shortWeekday(shown.monday + index)).frame(maxWidth: .infinity)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6).font(.footnote).foregroundStyle(Color.ink3).fixedPlaceSize()
            .padding(.top, 8).accessibilityHidden(true)
            Bars(values: intensity.weeks.map(\.total), marked: week ?? intensity.weeks.count - 1, goal: intensity.goal,
                 held: $week, label: "Weeks") {
                "Week of \(words.date(intensity.weeks[$0].monday)), \(intensity.weeks[$0].total ?? 0)"
            }
            .frame(height: 48).padding(.top, 22)
            Ends("8 weeks ago", "This week").accessibilityHidden(true)
        }
        .padding(18).panel()
    }
}

// MARK: VO2 max

private struct FitnessCard: View {
    var fitness: TrainingPage.Fitness
    var course: [TrainingPage.Fitness.Value]
    var ranges: Binding<CourseRange>?
    var today: Int
    var words: Words
    @State private var held: Int?

    var body: some View {
        let shown: TrainingPage.Fitness.Value = course[min(held ?? course.count - 1, course.count - 1)]
        VStack(alignment: .leading, spacing: 0) {
            Header(title: held == nil ? "VO2 max" : words.date(shown.day), value: words.number(shown.value))
            if let ranges { RangeSwitch(range: ranges).padding(.top, 14) }
            if course.count > 1 {
                let values: [Double] = course.map(\.value)
                DayGraph(days: course.map(\.day), values: values,
                         bounds: (values.min() ?? 0) - 1...(values.max() ?? 0) + 1,
                         label: "VO2 max", today: today, words: words, held: $held)
                    .frame(height: 76).padding(.top, 18)
                DayEnds(from: course[0].day, to: course[course.count - 1].day, words: words)
            }
            if let age = fitness.age {
                Hairline().padding(.top, 18).padding(.bottom, 14)
                HStack {
                    Text("Fitness age")
                    Spacer()
                    Text(words.number(Double(age))).fontWeight(.semibold)
                }
                .monospacedDigit().foregroundStyle(Color.ink).accessibilityElement(children: .combine)
            }
        }
        .padding(18).panel()
    }
}

// MARK: Pieces

private struct Header: View {
    var title: String
    var value: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { name; Spacer(minLength: 0); figure }
            VStack(alignment: .leading, spacing: 4) { name; figure }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var name: some View { Text(title).font(.head(19)).foregroundStyle(Color.ink).titleSize() }
    private var figure: some View { Text(value).font(.system(.headline)).monospacedDigit().foregroundStyle(Color.ink) }
}

private struct RangeSwitch: View {
    @Binding var range: CourseRange

    var body: some View {
        Picker("Range", selection: $range) {
            Text("3 months").tag(CourseRange.months)
            Text("Year").tag(CourseRange.year)
            Text("All").tag(CourseRange.all)
        }
        .pickerStyle(.segmented)
    }
}

private struct Small: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.footnote).foregroundStyle(Color.ink3).fixedPlaceSize().padding(.top, 10)
    }
}

private struct Ends: View {
    var from: String, to: String
    init(_ from: String, _ to: String) { (self.from, self.to) = (from, to) }
    var body: some View { HStack { Text(from); Spacer(); Text(to) }.modifier(Small()) }
}

/// The first and last day of a course: by month once it spans more than two.
private struct DayEnds: View {
    var from: Int, to: Int
    var words: Words

    var body: some View {
        if to - from > 400 { Ends(year(from), year(to)) }
        else if to - from > 60 { Ends(words.month(from), words.month(to)) }
        else { Ends(words.date(from), words.date(to)) }
    }

    private func year(_ day: Int) -> String {
        var format = Date.FormatStyle.dateTime.month(.abbreviated).year().locale(words.locale)
        format.timeZone = .gmt
        return Date(timeIntervalSince1970: Double(day) * 86400 + 43200).formatted(format)
    }
}

/// A click for each new place under the finger, a stop at both ends.
@MainActor
private func feel(_ index: Int, after old: Int?, count: Int) {
    guard let old else { return Clicker.shared.wake() }
    if index != old { Clicker.shared.play(index == 0 || index == count - 1 ? .end : .step) }
}

/// Values over their days as a line with a dot at the newest, or under the finger.
private struct DayGraph: View {
    var days: [Int]
    var values: [Double]
    var bounds: ClosedRange<Double>
    var label: String
    var today: Int
    var words: Words
    @Binding var held: Int?

    var body: some View {
        let mark: Int = min(held ?? days.count - 1, days.count - 1)
        GeometryReader { space in
            let size: CGSize = space.size
            ZStack(alignment: .topLeading) {
                CourseLine(days: days, values: values, bounds: bounds).equatable()
                if held != nil {
                    Rectangle().fill(Color.ink).frame(width: 2, height: size.height)
                        .offset(x: x(mark, size.width) - 1)
                }
                Circle().fill(Color.accent).frame(width: 12, height: 12).padding(3).background(Color.panel, in: .circle)
                    .offset(x: x(mark, size.width) - 9, y: y(mark, size.height) - 9)
            }
            .contentShape(.rect)
            .gesture(Scrub(move: { hold(nearest($0.x, size.width)) }, end: { held = nil }))
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(words.day(days[mark], today: today)), \(words.number(values[mark]))")
        .accessibilityAdjustableAction { direction in
            held = min(max(mark + (direction == .increment ? 1 : -1), 0), days.count - 1)
        }
    }

    private func x(_ index: Int, _ width: Double) -> Double {
        CourseLine.x(days[index], in: days, width)
    }

    private func y(_ index: Int, _ height: Double) -> Double {
        CourseLine.y(values[index], in: bounds, height)
    }

    /// The reading closest to the finger; days are in order.
    private func nearest(_ place: Double, _ width: Double) -> Int {
        let first = days[0], whole = Double(max(days[days.count - 1] - first, 1))
        let day = Double(first) + (place - 6) / max(width - 12, 1) * whole
        var low = 0, high = days.count - 1
        while low < high {
            let middle = (low + high) / 2
            if Double(days[middle]) < day { low = middle + 1 } else { high = middle }
        }
        return low > 0 && day - Double(days[low - 1]) < Double(days[low]) - day ? low - 1 : low
    }

    private func hold(_ index: Int) {
        feel(index, after: held, count: days.count)
        held = index
    }
}

/// The line alone, so that a finger moves only what marks its place.
private struct CourseLine: View, Equatable {
    var days: [Int]
    var values: [Double]
    var bounds: ClosedRange<Double>

    static func x(_ day: Int, in days: [Int], _ width: Double) -> Double {
        6 + Double(day - days[0]) / Double(max(days[days.count - 1] - days[0], 1)) * (width - 12)
    }

    static func y(_ value: Double, in bounds: ClosedRange<Double>, _ height: Double) -> Double {
        9 + (1 - (value - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound)) * (height - 18)
    }

    var body: some View {
        Canvas { context, size in
            var line = Path()
            line.addLines(days.indices.map {
                CGPoint(x: Self.x(days[$0], in: days, size.width), y: Self.y(values[$0], in: bounds, size.height))
            })
            context.stroke(line, with: .color(.accent), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Bars from one floor, with the pale band or the goal behind them and the marked one in the accent colour.
private struct Bars: View {
    var values: [Int?]
    var marked: Int?
    var band: ClosedRange<Int>? = nil
    var goal: Int? = nil
    @Binding var held: Int?
    var label: String
    var spoken: (Int) -> String

    var body: some View {
        GeometryReader { space in
            Canvas { context, size in draw(context, size) }
                .contentShape(.rect)
                .gesture(Scrub(move: { hold(Int($0.x / max(space.size.width, 1) * Double(values.count))) },
                               end: { held = nil }))
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue(spoken(min(marked ?? values.count - 1, values.count - 1)))
        .accessibilityAdjustableAction { direction in
            held = min(max((marked ?? values.count - 1) + (direction == .increment ? 1 : -1), 0), values.count - 1)
        }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let highest: Int = max(values.compactMap(\.self).max() ?? 0, band?.upperBound ?? 0, goal ?? 0, 1)
        let most = Double(highest) * 1.14
        let step = (size.width + 8) / Double(values.count)
        if let band {
            let top = size.height * (1 - Double(band.upperBound) / most)
            let rect = CGRect(x: 0, y: top, width: size.width, height: Double(band.upperBound - band.lowerBound) / most * size.height)
            context.fill(Path(roundedRect: rect.insetBy(dx: -6, dy: 0), cornerRadius: 8), with: .color(.energy.opacity(0.2)))
        }
        for (i, value) in values.enumerated() {
            let value = value ?? 0
            let height = max(Double(value) / most * size.height, 3)
            let bar = CGRect(x: Double(i) * step, y: size.height - height, width: step - 8, height: height)
            let color: Color = i == marked ? .accent : value > 0 ? .quiet : .faint
            context.fill(Path(roundedRect: bar, cornerRadius: min(6, height / 2)), with: .color(color))
        }
        if let goal {
            let top = size.height * (1 - Double(goal) / most)
            context.fill(Path(CGRect(x: 0, y: top, width: size.width, height: 1.5)), with: .color(.ink3))
        }
    }

    private func hold(_ index: Int) {
        let index = min(max(index, 0), values.count - 1)
        feel(index, after: held, count: values.count)
        held = index
    }
}
