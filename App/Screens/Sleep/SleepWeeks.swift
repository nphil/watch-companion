import ScreenData
import SwiftUI

/// The nights and naps of the day, under the night.
struct SleepNaps: View {
    var naps: [ClosedRange<Double>]
    var words: Words

    var body: some View {
        if !naps.isEmpty {
            Card {
                ForEach(naps, id: \.lowerBound) { nap in
                    Row("powersleep", "Nap, \(words.time(nap.lowerBound)) to \(words.time(nap.upperBound))",
                        words.length(nap.upperBound - nap.lowerBound))
                }
            }
            .padding(.top, 20)
        }
    }
}

/// Seven nights from bedtime to waking, side by side; a finger pages back through all weeks there are.
struct SleepWeeks: View {
    var history: SleepHistory
    var today: Int
    var words: Words
    @Binding var week: Int?
    @Binding var chosen: Int?
    var pick: () -> Void

    var body: some View {
        // Week 0 ends today; the oldest stands at the left.
        let count = max(today - (history.first ?? today), 0) / 7 + 1
        VStack(spacing: 0) {
            title
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach((0..<count).reversed(), id: \.self) { back in
                        WeekOfNights(history: history, last: today - back * 7, words: words, chosen: $chosen)
                            .containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $week)
            .defaultScrollAnchor(.trailing)
            .scrollIndicators(.hidden)
            .frame(height: 196)
            .fixedPlaceSize()
        }
    }

    private var title: some View {
        let back = week ?? 0, last = today - back * 7
        return HStack(alignment: .firstTextBaseline) {
            SectionTitle(back == 0 ? "Last 7 nights" : "\(words.date(last - 6)) to \(words.date(last))")
            Button(action: pick) {
                HStack(spacing: 4) {
                    Text(words.month(last))
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(Color.accent).frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(PressStyle()).titleSize()
            .padding(.top, 30).padding(.bottom, 12)
            .accessibilityLabel("Choose a night")
        }
    }
}

private struct WeekOfNights: View {
    var history: SleepHistory
    var last: Int
    var words: Words
    @Binding var chosen: Int?

    var body: some View {
        let days: [Int] = Array(last - 6...last)
        let entries = days.compactMap { history.days[$0] }
        let spans: [ClosedRange<Double>] = entries.compactMap(\.night) + entries.flatMap(\.naps)
        // Minutes from the midnight before waking.
        let from = min(spans.map(\.lowerBound).min() ?? 0, -120), to = max(spans.map(\.upperBound).max() ?? 0, 480)
        let y = { (minute: Double) in (minute - from) / (to - from) * 168 }
        VStack(spacing: 10) {
            ZStack(alignment: .topLeading) {
                ForEach([0.0, 360], id: \.self) { minute in
                    HStack(spacing: 6) {
                        Hairline()
                        Text(words.hour(Int(minute) / 60)).font(.system(size: 13)).foregroundStyle(Color.ink3)
                            .frame(width: 42, alignment: .trailing)
                    }
                    .frame(height: 16).offset(y: y(minute) - 8)
                }
                HStack(spacing: 0) {
                    ForEach(days, id: \.self) { day in bar(day, y) }
                }
                .padding(.trailing, 48)
            }
            .frame(height: 168)
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    Text(words.shortWeekday(day)).font(.system(size: 13, weight: day == chosen ? .semibold : .regular))
                        .foregroundStyle(day == chosen ? Color.ink : .ink2).lineLimit(1).frame(maxWidth: .infinity)
                }
            }
            .padding(.trailing, 48).accessibilityHidden(true)
        }
    }

    private func bar(_ day: Int, _ y: @escaping (Double) -> Double) -> some View {
        let isChosen = day == chosen, entry = history.days[day]
        let color: Color = isChosen ? SleepStage.light.color : .quiet
        return Button { withAnimation(.settle) { chosen = day } } label: {
            ZStack(alignment: .top) {
                Color.clear
                if let night = entry?.night {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(color)
                        .frame(maxWidth: 26).frame(height: max(y(night.upperBound) - y(night.lowerBound), 18))
                        .offset(y: y(night.lowerBound))
                }
                ForEach(entry?.naps ?? [], id: \.lowerBound) { nap in
                    Capsule().fill(color).frame(maxWidth: 26).frame(height: max(y(nap.upperBound) - y(nap.lowerBound), 6))
                        .offset(y: y(nap.lowerBound))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words.weekday(day))
        .accessibilityValue(entry.map { words.length($0.total) } ?? "")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
