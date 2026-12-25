import ScreenData
import SwiftUI

/// What else was measured in the night, one strip below the other. One finger is at one moment in all of them and in
/// the night above.
struct SleepThrough: View {
    var night: SleepNight
    var words: Words
    var held: Double?
    var move: (Double) -> Void
    var end: () -> Void
    var tap: (Double) -> Void

    var body: some View {
        let counted = night.awakenings != nil || night.restlessMoments != nil || night.skinTemperature != nil
        VStack(spacing: 0) {
            if !night.strips.isEmpty || counted {
                HStack(alignment: .firstTextBaseline) {
                    SectionTitle("Through the night")
                    Text(held.map { words.time($0) } ?? " ").foregroundStyle(Color.ink2).monospacedDigit()
                        .padding(.top, 30).padding(.bottom, 12).accessibilityHidden(true)
                }
            }
            VStack(spacing: 20) {
                ForEach(night.strips) { strip in row(strip) }
            }
            if counted { counts.padding(.top, night.strips.isEmpty ? 0 : 20) }
        }
    }

    private func row(_ strip: SleepStrip) -> some View {
        let slept = night.slept
        let value: String = held.flatMap { night.value(strip.kind, at: $0) }.map { text($0, strip.kind) }
            ?? summary(strip)
        return VStack(spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    Text(title(strip.kind)).foregroundStyle(Color.ink)
                    Spacer(minLength: 12)
                    Text(value).fontWeight(.semibold).foregroundStyle(Color.ink)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(strip.kind)).foregroundStyle(Color.ink)
                    Text(value).fontWeight(.semibold).foregroundStyle(Color.ink)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .monospacedDigit()
            HStack(spacing: 6) {
                GeometryReader { space in
                    let minute = { (x: CGFloat) in
                        slept.start + min(max(Double(x / space.size.width), 0), 1) * (slept.end - slept.start - 0.1)
                    }
                    StripLine(strip: strip, color: color(strip.kind))
                        .overlay(alignment: .leading) {
                            if let held {
                                let share = (held - slept.start) / max(slept.end - slept.start, 1)
                                Rectangle().fill(Color.ink).frame(width: 1.5)
                                    .offset(x: share * space.size.width - 0.75)
                            }
                        }
                        .contentShape(.rect)
                        .gesture(Scrub(move: { move(minute($0.x)) }, end: end))
                        .onTapGesture { tap(minute($0.x)) }
                }
                VStack(alignment: .trailing) {
                    Text(words.number(strip.highest))
                    if words.number(strip.lowest) != words.number(strip.highest) {
                        Spacer(minLength: 0)
                        Text(words.number(strip.lowest))
                    }
                }
                .font(.caption2).foregroundStyle(Color.ink3).monospacedDigit().frame(width: 26, alignment: .trailing)
            }
            .frame(height: 52).fixedPlaceSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title(strip.kind))
        .accessibilityValue("\(summary(strip)), \(words.number(strip.lowest)) to \(words.number(strip.highest))")
    }

    private var counts: some View {
        Card {
            if let value = night.awakenings { Row("eye", "Awakenings", "\(value)") }
            if let value = night.restlessMoments { Row("waveform", "Restless moments", "\(value)") }
            if let value = night.skinTemperature { Row("thermometer.medium", "Skin temperature", difference(value)) }
        }
    }

    /// Degrees away from normal, in the degrees of the iPhone.
    private func difference(_ celsius: Double) -> String {
        let value = words.locale.measurementSystem == .us ? celsius * 1.8 : celsius
        return "\(value > 0 ? "+" : "")\(words.number(value, places: 1))°"
    }

    private func title(_ kind: SleepStrip.Kind) -> String {
        switch kind {
        case .heart: "Heart rate"
        case .breathing: "Breathing"
        case .oxygen: "Blood oxygen"
        case .stress: "Stress"
        case .energy: "Energy"
        }
    }

    private func color(_ kind: SleepStrip.Kind) -> Color {
        switch kind {
        case .heart: .heart
        case .breathing: SleepStage.dreaming.color
        case .oxygen: SleepStage.light.color
        case .stress: .stress
        case .energy: .energy
        }
    }

    private func text(_ value: Double, _ kind: SleepStrip.Kind) -> String {
        switch kind {
        case .heart: "\(words.number(value)) bpm"
        case .breathing: "\(words.number(value, places: 1)) breaths/min"
        case .oxygen: "\(words.number(value))%"
        case .stress, .energy: words.number(value)
        }
    }

    /// What the night says as a whole.
    private func summary(_ strip: SleepStrip) -> String {
        switch strip.kind {
        case .heart: "Lowest \(words.number(strip.lowest)) bpm"
        case .oxygen: "\(words.number(strip.average))%, lowest \(words.number(strip.lowest))%"
        case .energy: "\(strip.change > 0 ? "+" : "")\(words.number(strip.change))"
        case .breathing, .stress: text(strip.average, strip.kind)
        }
    }
}

/// A line on its own scale, broken where nothing was read for longer than a sensor pauses.
private struct StripLine: View, Equatable {
    var strip: SleepStrip
    var color: Color

    var body: some View {
        Canvas { context, size in
            // What stays the same all night is a line in the middle.
            let range = max(strip.highest - strip.lowest, 1), air = (range - (strip.highest - strip.lowest)) / 2
            let step = size.width / Double(max(strip.values.count, 2) - 1)
            var line = Path(), last = -9
            for (i, value) in strip.values.enumerated() where !value.isNaN {
                let y = size.height - 2 - (Double(value) - strip.lowest + air) / range * (size.height - 4)
                let point = CGPoint(x: Double(i) * step, y: y)
                if i - last > 4 { line.move(to: point) } else { line.addLine(to: point) }
                last = i
            }
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .overlay(alignment: .bottom) { Hairline() }
    }
}
