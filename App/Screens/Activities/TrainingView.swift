import ScreenData
import SwiftUI

/// Three cards: when the person is ready again, eight weeks of load, and how fit that made them.
struct TrainingView: View {
    var book: Book
    @State private var page: TrainingPage?

    var body: some View {
        let words = book.words
        ScrollView {
            VStack(spacing: 12) {
                if let recovery = page?.recovery {
                    TrainingCard(title: "Recovery", value: words.left(recovery.left)) {
                        GeometryReader { space in
                            ZStack(alignment: .leading) {
                                Rectangle().fill(Color.raised)
                                RoundedRectangle(cornerRadius: 4).fill(Color.accent).frame(width: max(recovery.share, 0) * space.size.width)
                            }
                            .clipShape(.rect(cornerRadius: 4))
                        }
                        .frame(height: 12).accessibilityHidden(true)
                        Ends("Now", "\(words.shortWeekday(Clock.day(of: recovery.end))) \(words.hour(Int(Clock.ofDay(recovery.end) / 60)))")
                    }
                }
                if let load = page?.load {
                    TrainingCard(title: "Training load", value: words.number(Double(load.value))) {
                        LoadBars(load: load).frame(height: 132).accessibilityHidden(true)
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
                    }
                }
                if let fitness = page?.fitness {
                    TrainingCard(title: "VO2 max", value: words.number(fitness.value)) {
                        if let first = fitness.course.first?.day, let last = fitness.course.last?.day, first < last {
                            Course(course: fitness.course).frame(height: 76).padding(.top, 8).accessibilityHidden(true)
                            if last - first > 60 { Ends(words.month(first), words.month(last)) }
                            else { Ends(words.date(first), words.date(last)) }
                        }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle("Training").navigationBarTitleDisplayMode(.inline)
        .settles("training", when: page != nil)
        .task(id: book.edition) {
            let now = book.now
            page = await book.read { try $0.training(now: now) } ?? nil
        }
    }
}

extension TrainingPage {
    /// What the row that opens the page says: recovery while there is some, else the next thing known.
    func headline(_ words: Words) -> (title: String, value: String) {
        if let recovery { return ("Recovery", words.left(recovery.left)) }
        if let load { return ("Training load", words.number(Double(load.value))) }
        return ("VO2 max", fitness.map { words.number($0.value) } ?? "")
    }
}

private struct TrainingCard<Picture: View>: View {
    var title: String
    var value: String
    @ViewBuilder var picture: Picture

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(title).font(.head(19)).foregroundStyle(Color.ink).titleSize()
                Spacer(minLength: 0)
                Text(value).font(.system(.headline)).monospacedDigit().foregroundStyle(Color.ink)
            }
            .padding(.bottom, 18)
            picture
        }
        .padding(18).panel()
        .accessibilityElement(children: .combine)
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

/// Eight weeks against the pale band.
private struct LoadBars: View {
    var load: TrainingPage.Load

    var body: some View {
        Canvas { context, size in
            let most = Double(max(load.weeks.compactMap(\.self).max() ?? 0, load.optimal?.upperBound ?? 0, 1)) * 1.14
            let step = (size.width + 8) / Double(load.weeks.count)
            if let band = load.optimal {
                let top = size.height * (1 - Double(band.upperBound) / most)
                let rect = CGRect(x: 0, y: top, width: size.width, height: Double(band.upperBound - band.lowerBound) / most * size.height)
                context.fill(Path(roundedRect: rect.insetBy(dx: -6, dy: 0), cornerRadius: 8), with: .color(.energy.opacity(0.2)))
            }
            for (i, week) in load.weeks.enumerated() {
                guard let week, week > 0 else { continue }
                let height = max(Double(week) / most * size.height, 3)
                let bar = CGRect(x: Double(i) * step, y: size.height - height, width: step - 8, height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: min(6, height / 2)),
                             with: .color(i == load.weeks.count - 1 ? .accent : .stages[1]))
            }
        }
        .padding(.horizontal, 0)
    }
}

/// The values over their days as a line that ends in a dot.
private struct Course: View {
    var course: [TrainingPage.Fitness.Value]

    var body: some View {
        Canvas { context, size in
            let values = course.map(\.value), low = (values.min() ?? 0) - 1, high = (values.max() ?? 0) + 1
            let first = course[0].day, whole = Double(max(course[course.count - 1].day - first, 1)), width = size.width - 8
            let points = course.map {
                CGPoint(x: Double($0.day - first) / whole * width, y: (1 - ($0.value - low) / (high - low)) * size.height)
            }
            var line = Path()
            line.addLines(points)
            context.stroke(line, with: .color(.accent), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            let end = points[points.count - 1]
            func dot(_ radius: Double, _ color: Color) {
                context.fill(Path(ellipseIn: CGRect(x: end.x - radius, y: end.y - radius, width: 2 * radius, height: 2 * radius)), with: .color(color))
            }
            dot(9, .panel)
            dot(6, .accent)
        }
    }
}
