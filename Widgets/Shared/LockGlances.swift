import Glance
import ScreenData
import SwiftUI
import WidgetKit

/// A share as iOS's own round gauge: it looks right on every wallpaper. In its gap the sign, or the time of an old value.
struct GaugeGlance<Sign: View>: View {
    var value: Int
    var name: String
    var isSensitive = true
    var stamp: String?
    @ViewBuilder var sign: Sign

    var body: some View {
        Gauge(value: Double(value), in: 0...100) {
            if let stamp { Text(stamp).minimumScaleFactor(0.6) } else { sign }
        } currentValueLabel: {
            Text("\(value)").privacySensitive(isSensitive)
        }
        .gaugeStyle(.accessoryCircular)
        .widgetAccentable()
        .accessibilityElement(children: .ignore).accessibilityLabel(name)
        .accessibilityValue([String(value), stamp].compactMap(\.self).joined(separator: ", "))
    }
}

struct HeartGlance: View {
    var reading: Glance.Reading
    var stamp: String?

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            // Never three rows: the circle has room for two.
            VStack(spacing: 0) {
                HStack(spacing: 2) {
                    Image(systemName: "heart.fill").font(.system(size: stamp == nil ? 11 : 8)).widgetAccentable()
                    if let stamp { Text(stamp).font(.system(size: 10, weight: .medium)).opacity(0.8) }
                }
                Text("\(reading.value)").font(.figure(22, .semibold)).privacySensitive()
            }
            .lineLimit(1).minimumScaleFactor(0.7).padding(6)
        }
        .clipShape(.circle)
        .accessibilityElement(children: .ignore).accessibilityLabel("Heart rate")
        .accessibilityValue(["\(reading.value)", stamp].compactMap(\.self).joined(separator: ", "))
    }
}

/// Last night in one row of the Lock Screen: how long, and its line.
struct NightRowGlance: View {
    var night: NightOfDay.Slept
    /// The day of an old one.
    var stamp: String?
    var words: Words

    @Environment(\.redactionReasons) private var redactions

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: "moon.fill").font(.system(size: 12)).widgetAccentable()
                Text(words.length(night.asleep)).font(.figure(17, .semibold)).privacySensitive()
                if let stamp { Text(stamp).font(.system(size: 13)).opacity(0.75) }
            }
            .lineLimit(1)
            if !redactions.contains(.privacy) {
                NightGraph(night: night, tone: .white).frame(maxHeight: 32).widgetAccentable()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine).accessibilityLabel("Sleep")
    }
}

/// The line above the clock: iOS draws one sign and one text there.
struct LineGlance: View {
    var glance: Glance
    var now: Double
    var words: Words

    var body: some View {
        if let main = glance.main {
            Label { Text(text(main.reading)).privacySensitive() } icon: { Image(systemName: main.measure.symbol) }
        } else {
            Label("No watch", image: "WatchOff")
        }
    }

    private func text(_ reading: Glance.Reading) -> String {
        if Glance.isOld(reading.minute, at: now) { return "\(reading.value) · \(words.stamp(reading.minute, now: now))" }
        guard let steps = glance.steps, glance.main?.measure != .steps else { return "\(reading.value)" }
        return "\(reading.value) · \(words.number(Double(steps.value))) steps"
    }
}
