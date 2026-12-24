import Glance
import ScreenData
import SwiftUI
import WidgetKit

/// The second ink. iOS keeps only how see-through a colour is where it does the colouring.
struct SoftInk: ViewModifier {
    @Environment(\.widgetRenderingMode) private var mode

    func body(content: Content) -> some View {
        content.foregroundStyle(mode.isPlain ? Color.white.opacity(0.7) : .ink2)
    }
}

/// Before there is a watch, or right after an update until the app has run.
struct EmptyGlance: View {
    var body: some View {
        VStack(spacing: 8) {
            BrandMark(size: 40)
            Text("No watch").font(.system(size: 13, weight: .medium)).modifier(SoftInk())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Today: the ring with the one number, and wide the others beside it.
struct TodayGlance: View {
    var glance: Glance
    var now: Double
    var words: Words
    var isWide: Bool

    @Environment(\.redactionReasons) private var redactions

    var body: some View {
        if isWide {
            HStack(spacing: 22) {
                ring.aspectRatio(1, contentMode: .fit)
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(glance.others, id: \.measure) { other in
                        Figure(measure: other.measure, reading: other.reading, now: now, words: words)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
        } else {
            ring.padding(11)
        }
    }

    private var ring: some View {
        ZStack {
            DayRing(glance: glance, now: now, isHidden: redactions.contains(.privacy))
            if let main = glance.main { MainNumber(measure: main.measure, reading: main.reading, now: now, words: words) }
        }
    }
}

/// The number in the ring. Under it what it is, or, once it is old, when it was.
private struct MainNumber: View {
    var measure: Measure
    var reading: Glance.Reading
    var now: Double
    var words: Words

    var body: some View {
        let isOld: Bool = Glance.isOld(reading.minute, at: now)
        VStack(spacing: -2) {
            Text(words.number(Double(reading.value))).font(.figure(reading.value > 999 ? 25 : 36, .semibold)).tracking(-0.8)
                .foregroundStyle(Color.ink).privacySensitive()
            Text(isOld ? words.stamp(reading.minute, now: now) : measure.unit)
                .font(.system(size: 12, weight: .medium)).modifier(SoftInk())
        }
        .lineLimit(1).fixedSize()
        .accessibilityElement(children: .combine).accessibilityLabel(measure.title)
        .accessibilityValue("\(reading.value)\(isOld ? ", \(words.stamp(reading.minute, now: now))" : "")")
    }
}

private struct Figure: View {
    var measure: Measure
    var reading: Glance.Reading
    var now: Double
    var words: Words

    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let isOld: Bool = Glance.isOld(reading.minute, at: now)
        HStack(spacing: 10) {
            Image(systemName: measure.symbol).font(.system(size: 14, weight: .semibold)).frame(width: 20)
                .foregroundStyle(mode.isPlain ? Color.white : measure.color).widgetAccentable()
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(words.number(Double(reading.value))).font(.figure(23, .semibold)).tracking(-0.3)
                    .foregroundStyle(Color.ink).privacySensitive()
                Text(isOld ? words.stamp(reading.minute, now: now) : measure.unit)
                    .font(.system(size: 13)).modifier(SoftInk())
            }
            .lineLimit(1).minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine).accessibilityLabel(measure.title)
    }
}

/// Last night as its line. Wide, with the times it began and ended.
struct SleepGlance: View {
    var glance: Glance
    var now: Double
    var words: Words
    var isWide: Bool

    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.redactionReasons) private var redactions

    var body: some View {
        switch glance.night {
        case .slept(let night): slept(night)
        case .notWorn(let day): missing("Not worn", Clock.day(of: now) == day ? nil : words.shortWeekday(day))
        case nil: missing("No sleep yet", nil)
        }
    }

    private func slept(_ night: NightOfDay.Slept) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if isWide {
                HStack(alignment: .firstTextBaseline) {
                    length(night)
                    Spacer(minLength: 8)
                    note(night)
                }
            } else {
                length(night)
                note(night).padding(.top, 1)
            }
            line(night).padding(.top, isWide ? 10 : 12)
            if isWide {
                HStack {
                    Text(words.time(night.start))
                    Spacer()
                    Text(words.time(night.end))
                }
                .font(.system(size: 13)).modifier(SoftInk()).privacySensitive().padding(.top, 8)
            }
        }
        .lineLimit(1)
        .padding(16)
        .accessibilityElement(children: .combine).accessibilityLabel("Sleep")
    }

    private func length(_ night: NightOfDay.Slept) -> some View {
        Text(words.length(night.asleep)).font(.figure(23, .semibold)).tracking(-0.4).foregroundStyle(Color.ink)
            .minimumScaleFactor(0.7).privacySensitive()
    }

    @ViewBuilder
    private func note(_ night: NightOfDay.Slept) -> some View {
        let day: String? = glance.isNightOld(at: now) ? words.stamp(night.end, now: now) : nil
        let score: String? = night.score.map { "Score \($0)" }
        let parts: [String] = [day, score].compactMap(\.self)
        if !parts.isEmpty {
            Text(parts.joined(separator: " · ")).font(.system(size: 13, weight: .medium)).modifier(SoftInk())
                .privacySensitive()
        }
    }

    @ViewBuilder
    private func line(_ night: NightOfDay.Slept) -> some View {
        if redactions.contains(.privacy) {
            Capsule().fill(Color.faint).frame(height: 3).frame(maxHeight: .infinity)
        } else {
            NightGraph(night: night, size: isWide ? .page : .row, tone: mode.isPlain ? .white : nil).widgetAccentable()
        }
    }

    private func missing(_ text: String, _ day: String?) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "moon").font(.system(size: 26)).foregroundStyle(Color.ink3)
            Text([day, text].compactMap(\.self).joined(separator: " · "))
                .font(.system(size: 13, weight: .medium)).modifier(SoftInk())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The watch's battery and how long it lasts.
struct WatchGlance: View {
    var battery: Glance.Battery
    var isOld: Bool
    var now: Double
    var words: Words

    var body: some View {
        VStack(spacing: 9) {
            BatteryRing(percent: battery.percent, size: 92)
            if isOld {
                note(words.stamp(battery.minute, now: now))
            } else if let days = battery.daysLeft {
                note(days == 1 ? "1 day left" : "\(days) days left")
            }
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.ink).lineLimit(1)
    }
}
