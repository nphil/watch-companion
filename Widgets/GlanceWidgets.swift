import Glance
import ScreenData
import SwiftUI
import WidgetKit

private let words = Words()

/// The app's ground under a widget of the Home Screen, and the page it opens. iOS takes the ground away where it draws
/// its own.
private extension View {
    func glance(opens goal: Goal) -> some View {
        widgetURL(goal.url).containerBackground(Color.ground, for: .widget)
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: GlanceKind.today.rawValue, provider: GlanceProvider(kind: .today)) { entry in
            TodayPlace(entry: entry).glance(opens: .today)
        }
        .configurationDisplayName("Today")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline])
        .contentMarginsDisabled()
    }
}

private struct TodayPlace: View {
    var entry: GlanceEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .accessoryInline {
            LineGlance(glance: entry.glance ?? Glance(), now: entry.now, words: words)
        } else if let glance = entry.glance {
            TodayGlance(glance: glance, now: entry.now, words: words, isWide: family == .systemMedium)
        } else {
            EmptyGlance()
        }
    }
}

struct SleepWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: GlanceKind.sleep.rawValue, provider: GlanceProvider(kind: .sleep)) { entry in
            SleepPlace(entry: entry).glance(opens: .sleep)
        }
        .configurationDisplayName("Sleep")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
        .contentMarginsDisabled()
    }
}

private struct SleepPlace: View {
    var entry: GlanceEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .accessoryRectangular {
            if let glance = entry.glance, case .slept(let night) = glance.night {
                let isOld: Bool = glance.isNightOld(at: entry.now)
                NightRowGlance(night: night, stamp: isOld ? words.stamp(night.end, now: entry.now) : nil, words: words)
            } else {
                Label("No sleep yet", systemImage: "moon")
            }
        } else if let glance = entry.glance {
            SleepGlance(glance: glance, now: entry.now, words: words, isWide: family == .systemMedium)
        } else {
            EmptyGlance()
        }
    }
}

struct WatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: GlanceKind.watch.rawValue, provider: GlanceProvider(kind: .watch)) { entry in
            WatchPlace(entry: entry).glance(opens: .battery)
        }
        .configurationDisplayName("Watch")
        .supportedFamilies([.systemSmall, .accessoryCircular])
        .contentMarginsDisabled()
    }
}

private struct WatchPlace: View {
    var entry: GlanceEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let isOld: Bool = entry.glance?.isBatteryOld(at: entry.now) ?? false
        if let battery = entry.glance?.battery {
            if family == .accessoryCircular {
                GaugeGlance(value: battery.percent, name: "Watch battery", isSensitive: false,
                            stamp: isOld ? words.stamp(battery.minute, now: entry.now) : nil) {
                    Image(.watch).resizable().scaledToFit().frame(width: 13, height: 13)
                }
            } else {
                WatchGlance(battery: battery, isOld: isOld, now: entry.now, words: words)
            }
        } else if family == .accessoryCircular {
            NoValue { Image(.watchOff).resizable().scaledToFit().frame(width: 24, height: 24) }
        } else {
            EmptyGlance()
        }
    }
}

struct EnergyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: GlanceKind.energy.rawValue, provider: GlanceProvider(kind: .energy)) { entry in
            Group {
                if let reading = entry.glance?.energy {
                    GaugeGlance(value: reading.value, name: "Energy", stamp: stamp(reading, entry.now)) {
                        Image(systemName: "bolt.fill")
                    }
                } else {
                    NoValue { Image(systemName: "bolt.slash") }
                }
            }
            .glance(opens: .today)
        }
        .configurationDisplayName("Energy")
        .supportedFamilies([.accessoryCircular])
    }
}

struct HeartWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: GlanceKind.heart.rawValue, provider: GlanceProvider(kind: .heart)) { entry in
            Group {
                if let reading = entry.glance?.heart {
                    HeartGlance(reading: reading, stamp: stamp(reading, entry.now))
                } else {
                    NoValue { Image(systemName: "heart.slash") }
                }
            }
            .glance(opens: .today)
        }
        .configurationDisplayName("Heart rate")
        .supportedFamilies([.accessoryCircular])
    }
}

private func stamp(_ reading: Glance.Reading, _ now: Double) -> String? {
    Glance.isOld(reading.minute, at: now) ? words.shortStamp(reading.minute, now: now) : nil
}

private struct NoValue<Sign: View>: View {
    @ViewBuilder var sign: Sign

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            sign.font(.system(size: 20)).opacity(0.7)
        }
        .clipShape(.circle)
        .accessibilityLabel("No reading")
    }
}
