import ScreenData
import SwiftUI

/// What a row of the day opens.
enum DayPage: Hashable { case sleep, training }

/// The rest of the shown day: its night, its steps and, today, the vitals.
struct DaySheet: View {
    var book: Book
    var model: TodayModel
    var lift: SheetLift
    @Binding var opened: DayPage?
    /// What the tab bar covers.
    var bottom: CGFloat
    @State private var fits = true

    var body: some View {
        VStack(spacing: 0) {
            Button { lift.settle(open: !lift.isOpen) } label: {
                Capsule().fill(Color.ink3.opacity(0.7)).frame(width: 36, height: 5)
                    .frame(maxWidth: .infinity).frame(height: 24).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("The day").accessibilityValue(lift.isOpen ? "Open" : "Closed")
            ScrollView {
                VStack(spacing: 0) {
                    let day = model.ring.daySoFar(at: model.time.told)
                    let isToday = Clock.day(of: model.time.told) == book.today
                    Group(subviews: rows(day, isToday)) { rows in
                        ForEach(rows) { row in
                            row.padding(.top, row.id == rows.first?.id ? 0 : 14).padding(.bottom, 22)
                            if row.id != rows.last?.id { Hairline() }
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, bottom + 12)
            }
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
            .scrollDisabled(!lift.isOpen || fits)
            .onScrollGeometryChange(for: Bool.self) { $0.contentSize.height <= $0.containerSize.height + 1 } action: { fits = $1 }
        }
        .background(Color.panel, in: .rect(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous))
        .overlay(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous)
                .stroke(Color.edge, lineWidth: 1)
        }
        .contentShape(.rect)
        .gesture(pulling, including: .all)
    }

    /// What is not as usual and what the day brings, in the morning.
    private var briefing: String? {
        guard model.time.isLive, let facts = model.facts else { return nil }
        return Briefing(facts, now: book.now, words: book.words).sentence
    }

    @ViewBuilder
    private func rows(_ day: DaySoFar?, _ isToday: Bool) -> some View {
        if let briefing {
            Text(briefing).font(.system(.body, weight: .medium)).foregroundStyle(Color.ink)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                .onAppear { if !book.isSample { LinkModel.shared.journal.note("Briefing: on Today") } }
        }
        if let day {
            switch day.night {
            case .none: EmptyView()
            case .slept(let night):
                Button { opened = .sleep } label: { SleepRow(night: night, words: book.words) }.buttonStyle(PressStyle())
            case .notWorn:
                Button { opened = .sleep } label: {
                    HStack {
                        DayTitle("Sleep")
                        Text("Not worn").foregroundStyle(Color.ink2)
                        Chevron().padding(.leading, 8)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(PressStyle())
            }
            StepsRow(day: day, hour: Int(Clock.ofDay(model.time.told) / 60),
                     intensity: isToday ? model.training?.intensity?.today ?? 0 : 0, words: book.words)
            if isToday && !model.vitals.isEmpty { VitalsRows(vitals: model.vitals, words: book.words) }
            if isToday, let training = model.training {
                let (title, value) = training.headline(book.words)
                Button { opened = .training } label: {
                    HStack(spacing: 14) {
                        DayTitle(title)
                        Text(value).font(.system(.headline)).monospacedDigit().foregroundStyle(Color.ink)
                        Chevron()
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(PressStyle())
            }
        }
    }

    private var pulling: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { lift.pull(by: $0.translation.height) }
            .onEnded { lift.release(velocity: $0.velocity.height) }
    }
}

private struct DayTitle: View {
    var title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).font(.head(19)).foregroundStyle(Color.ink).titleSize()
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SleepRow: View {
    var night: NightOfDay.Slept
    var words: Words

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                DayTitle("Sleep")
                Text(words.length(night.asleep)).font(.system(.headline)).foregroundStyle(Color.ink)
                Chevron()
            }
            NightGraph(night: night).frame(height: 64)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sleep").accessibilityValue(words.length(night.asleep)).accessibilityAddTraits(.isButton)
    }
}

private struct StepsRow: View {
    var day: DaySoFar
    var hour: Int
    /// Today's intensity minutes.
    var intensity: Int
    var words: Words

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                DayTitle("Steps")
                Text(words.number(Double(day.steps))).font(.system(.headline)).monospacedDigit().foregroundStyle(Color.ink)
            }
            if day.steps > 0 { hours.frame(height: 52).accessibilityHidden(true) }
            if day.floors > 0 || day.calories != nil || intensity > 0 {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 24) { figures }
                    VStack(alignment: .leading, spacing: 8) { figures }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var figures: some View {
        if day.floors > 0 { figure("arrow.up.right", Double(day.floors), day.floors == 1 ? "floor" : "floors") }
        if let calories = day.calories { figure("flame", Double(calories), "cal") }
        if intensity > 0 { figure("bolt", Double(intensity), "intensity min") }
    }

    private var hours: some View {
        Canvas { context, size in
            let most = max(day.hours.max() ?? 0, 1200), step = size.width / 24, width = step - 2.6
            for (i, steps) in day.hours.enumerated() {
                let isEmpty = steps < 1 || i > hour
                let height = isEmpty ? 3 : max(4, sqrt(Double(steps / most)) * size.height)
                let bar = CGRect(x: Double(i) * step + 1.3, y: size.height - height, width: width, height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: min(4, height / 2)), with: .color(isEmpty ? .faint : .accent))
            }
        }
    }

    private func figure(_ symbol: String, _ value: Double, _ unit: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).foregroundStyle(Color.ink2).imageScale(.medium)
            Text("\(Text(words.number(value)).fontWeight(.semibold).foregroundStyle(Color.ink)) \(unit)")
                .foregroundStyle(Color.ink2).monospacedDigit()
        }
        .font(.callout)
    }
}

private struct VitalsRows: View {
    var vitals: [Vital]
    var words: Words

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            DayTitle("Vitals").accessibilityAddTraits(.isHeader)
            ForEach(vitals) { VitalRow(vital: $0, words: words) }
        }
    }
}

private struct VitalRow: View {
    var vital: Vital
    var words: Words

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                Text(vital.title).foregroundStyle(Color.ink).lineLimit(1).frame(width: 148, alignment: .leading)
                line.frame(width: 76).padding(.leading, 12)
                Spacer(minLength: 10)
                value.lineLimit(1).fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(vital.title).foregroundStyle(Color.ink)
                value
                line
            }
        }
        .font(.subheadline).frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    private var value: some View {
        Text("\(Text(vital.text(words)).fontWeight(.semibold).foregroundStyle(Color.ink)) \(Text(vital.unit).font(.footnote))")
            .foregroundStyle(Color.ink2)
    }

    /// The usual range as a pale band, and now as a dot.
    private var line: some View {
        GeometryReader { space in
            let width = space.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color.faint).frame(height: 2)
                if let usual = vital.usual {
                    let from = vital.place(usual.lowerBound) * width, to = vital.place(usual.upperBound) * width
                    Capsule().fill(Color.energy.opacity(0.42)).frame(width: max(to - from, 6), height: 8).offset(x: from)
                }
                Circle().fill(Color.ink).frame(width: 10, height: 10).padding(2.5).background(Color.panel, in: .circle)
                    .offset(x: vital.place(vital.value) * width - 7.5)
            }
            .frame(height: 16)
        }
        .frame(height: 16).accessibilityHidden(true)
    }
}

extension Vital {
    var title: String {
        switch kind {
        case .restingHeart: "Resting heart rate"
        case .variability: "HRV"
        case .breathing: "Breathing"
        case .oxygen: "Blood oxygen"
        }
    }

    var unit: String {
        switch kind {
        case .restingHeart: "bpm"
        case .variability: "ms"
        case .breathing: "breaths/min"
        case .oxygen: "%"
        }
    }

    func text(_ words: Words) -> String { words.number(value, places: kind == .breathing ? 1 : 0) }
}
