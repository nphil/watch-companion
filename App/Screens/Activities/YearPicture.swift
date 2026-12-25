import ScreenData
import SwiftUI

/// A year in twelve bars. A finger on them reads a month, a tap goes to it; a swipe above them changes the year.
struct YearPicture: View {
    var years: [LogYear]
    var shown: LogYear
    var words: Words
    var choose: (Int) -> Void
    /// Years times twelve plus the month.
    var jump: (Int) -> Void

    private enum Measure: CaseIterable { case time, distance, climb }

    @State private var measure = Measure.time
    @State private var held: Int? = Show.asked.page == "logheld" ? 8 : nil
    /// Where a swipe began, and whether it has changed the year.
    @State private var swipe: (from: Double, isDone: Bool)?
    @State private var width = 1.0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @ScaledMetric(relativeTo: .body) private var height = 110.0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            head.contentShape(.rect).gesture(swiping)
            bars
            legend
        }
        .padding(16).panel()
        .sensoryFeedback(.selection, trigger: shown.id)
        .settles("logheld", when: held != nil)
    }

    private var head: some View {
        let figures: LogFigures = held.map { shown.months[$0].total } ?? shown.total
        let name: String = held.map { "\(words.monthNames[$0]) \(shown.id)" } ?? "\(shown.id)"
        return VStack(alignment: .leading, spacing: 10) {
            Menu {
                ForEach(years.reversed()) { year in Button("\(year.id)") { choose(year.id) } }
            } label: {
                HStack(spacing: 6) {
                    Text(name).font(.head(22))
                    if years.count > 1 { Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold)) }
                }
                .foregroundStyle(Color.ink).frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.borderless).disabled(years.count < 2).titleSize()
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 8) { ForEach(Measure.allCases, id: \.self) { figure($0, figures) } }
                VStack(alignment: .leading, spacing: 8) { ForEach(Measure.allCases, id: \.self) { figure($0, figures) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func figure(_ kind: Measure, _ figures: LogFigures) -> some View {
        let isOn: Bool = measure == kind
        return Button { withAnimation(reducesMotion ? nil : .settle) { measure = kind } } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(text(kind, figures)).font(.head(22)).monospacedDigit().lineLimit(1)
                    .foregroundStyle(isOn ? Color.ink : .ink2)
                Text(title(kind)).font(.footnote).foregroundStyle(isOn ? Color.accent : .ink3)
            }
            .fixedSize().frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var bars: some View {
        let most: Double = max(shown.months.map { value(measure, $0.total) }.max() ?? 0, 1)
        return HStack(alignment: .bottom, spacing: 4) {
            ForEach(0..<12, id: \.self) { month in column(month, most) }
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .contentShape(.rect)
        .onTapGesture { place in jump(shown.id * 12 + month(at: place.x)) }
        .gesture(Scrub(move: { hold(month(at: $0.x)) }, end: { held = nil }))
    }

    private func column(_ month: Int, _ most: Double) -> some View {
        let data: LogYear.Month = shown.months[month]
        let isDim: Bool = held != nil && held != month
        let name: String = words.monthNames[month]
        return VStack(spacing: 6) {
            VStack(spacing: 1) {
                Spacer(minLength: 0)
                ForEach(sports, id: \.self) { sport in
                    let share: Double = data.sports[sport].map { value(measure, $0) / most } ?? 0
                    if share > 0 { sport.logColor.frame(height: max(height * share, 2)) }
                }
                if value(measure, data.total) == 0 { Color.faint.frame(height: 2) }
            }
            .frame(height: height)
            .clipShape(.rect(cornerRadius: 3))
            .opacity(isDim ? 0.4 : 1)
            Text(name.prefix(1)).font(.system(size: 11, weight: held == month ? .bold : .regular))
                .foregroundStyle(held == month ? Color.ink : .ink2)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(Measure.allCases.map { text($0, data.total) }.joined(separator: ", "))
        .accessibilityAction { jump(shown.id * 12 + month) }
    }

    /// The groups of this year, in one order for every bar.
    private var sports: [Doing] {
        let present = Set(shown.months.flatMap(\.sports.keys))
        return [Doing.hiking, .running, .cycling, .walking, .swimming, .strength, .other].filter { present.contains($0) }
    }

    @ViewBuilder
    private var legend: some View {
        if sports.count > 1 {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { ForEach(sports, id: \.self) { key($0) } }
                VStack(alignment: .leading, spacing: 4) { ForEach(sports, id: \.self) { key($0) } }
            }
            .accessibilityHidden(true)
        }
    }

    private func key(_ sport: Doing) -> some View {
        HStack(spacing: 5) {
            Circle().fill(sport.logColor).frame(width: 8, height: 8)
            Text(sport.kind).font(.footnote).foregroundStyle(Color.ink2).lineLimit(1)
        }
    }

    private var swiping: some UIGestureRecognizerRepresentable {
        Scrub(move: { place in
            guard let began = swipe else { return swipe = (place.x, false) }
            guard !began.isDone, abs(place.x - began.from) > 50 else { return }
            swipe = (began.from, true)
            step(place.x > began.from ? -1 : 1)
        }, end: { swipe = nil })
    }

    /// Pulled to the right shows the year before.
    private func step(_ by: Int) {
        guard let index = years.firstIndex(where: { $0.id == shown.id }), years.indices.contains(index + by) else { return }
        withAnimation(reducesMotion ? nil : .settle) { choose(years[index + by].id) }
    }

    private func month(at x: Double) -> Int { min(max(Int(x / width * 12), 0), 11) }

    private func hold(_ month: Int) {
        if held == nil { Clicker.shared.wake() } else if held != month { Clicker.shared.play(.step) }
        held = month
    }

    private func value(_ kind: Measure, _ figures: LogFigures) -> Double {
        switch kind {
        case .time: figures.time
        case .distance: figures.distance
        case .climb: figures.climb
        }
    }

    private func text(_ kind: Measure, _ figures: LogFigures) -> String {
        switch kind {
        case .time: words.hours(figures.time)
        case .distance: words.wholeDistance(figures.distance)
        case .climb: words.height(figures.climb)
        }
    }

    private func title(_ kind: Measure) -> String {
        switch kind {
        case .time: "Time"
        case .distance: "Distance"
        case .climb: "Climb"
        }
    }
}

extension Doing {
    /// Calm tones that part the groups in a year.
    var logColor: Color {
        switch self {
        case .hiking: .accent
        case .running: .hard
        case .cycling: .energy
        case .walking: .quiet
        case .swimming: .lightSleep
        case .strength: .dreaming
        case .other: .ink3
        }
    }
}
