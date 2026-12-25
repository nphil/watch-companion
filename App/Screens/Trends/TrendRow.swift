import ScreenData
import SwiftUI

/// One measure: its name, where it stands against the usual, and its value.
struct TrendRow: View {
    /// The widths of the lane and of the values beside it.
    static let lane: CGFloat = 48, value: CGFloat = 76

    var measure: TrendMeasure
    /// Nil where the month has nothing of it.
    var mark: TrendMark?
    var words: Words
    var track: CGFloat
    var isStacked: Bool
    /// Every day, while too few are known for a usual.
    var days: [TrendStop]?

    var body: some View {
        Group {
            if isStacked {
                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { name.lineLimit(1); Spacer(minLength: 0); figure }
                        VStack(alignment: .leading, spacing: 2) { name; figure }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    picture.frame(width: track, height: 44)
                        .background {
                            if mark?.change != nil {
                                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.raised).frame(width: Self.lane)
                            }
                        }
                }
            } else {
                HStack(spacing: 0) {
                    name.lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
                    picture.frame(width: track)
                    figure.frame(width: Self.value, alignment: .trailing)
                }
            }
        }
        .frame(minHeight: 44).contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(measure.title).accessibilityValue(spoken).accessibilityAddTraits(.isButton)
    }

    private var name: some View {
        Text(measure.title).font(.callout).foregroundStyle(mark == nil ? Color.ink3 : .ink)
    }

    private var figure: some View {
        (mark.map { words.text($0.value, lowest: $0.lowest, of: measure, unit: .caption) } ?? Text(verbatim: ""))
            .font(.callout).fontWeight(.semibold).monospacedDigit().foregroundStyle(Color.ink)
            .lineLimit(1).minimumScaleFactor(0.75)
    }

    @ViewBuilder
    private var picture: some View {
        if let days {
            TrendSpark(days: days, tone: measure.tone).frame(height: 32).padding(.horizontal, 8)
        } else {
            TrendPip(measure: measure, mark: mark, words: words, track: track)
        }
    }

    private var spoken: String {
        guard let mark else { return "No data" }
        return [words.spoken(mark.value, lowest: mark.lowest, of: measure), words.spoken(mark, of: measure)]
            .compactMap(\.self).joined(separator: ", ")
    }
}

/// A quiet dot in the lane, or beside it the difference in the measure's colour.
private struct TrendPip: View {
    var measure: TrendMeasure
    var mark: TrendMark?
    var words: Words
    var track: CGFloat
    /// About the width of a digit in the pill: it only keeps the pill on its track.
    @ScaledMetric(relativeTo: .footnote) private var digit = 7.4
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        let isReal: Bool = mark?.isReal == true
        let text: String = mark?.change.map { words.difference($0, of: measure) } ?? ""
        ZStack {
            Circle().fill(Color.quiet).frame(width: 9, height: 9).opacity(isReal ? 0 : 1)
            TrendPill(text: text, tone: measure.tone).opacity(isReal ? 1 : 0)
        }
        .frame(maxWidth: .infinity)
        .offset(x: offset(text))
        .animation(reducesMotion ? nil : .spring(response: 0.2, dampingFraction: 1), value: mark?.place)
        .opacity(mark?.change == nil ? 0 : 1)
    }

    private func offset(_ text: String) -> CGFloat {
        let place: Double = mark?.place ?? 0, half: CGFloat = TrendRow.lane / 2
        guard abs(place) > 1 else { return place * (half - 7) }
        let edge: CGFloat = track / 2 - (16 + digit * CGFloat(text.count)) / 2 + 6
        let far: CGFloat = max(min(edge, half + 10 + (abs(place) - 1) * 15), 0)
        return place < 0 ? -far : far
    }
}

/// "−4", in the measure's colour.
struct TrendPill: View {
    var text: String
    var tone: Color

    var body: some View {
        Text(text).font(.footnote).fontWeight(.semibold).tracking(0).monospacedDigit().foregroundStyle(Color.ink)
            .padding(.horizontal, 8).frame(minHeight: 26)
            .background(tone.opacity(0.34), in: .capsule)
            .fixedSize()
    }
}

/// The first days, before anything is usual: a dot each while they are few, then a line.
private struct TrendSpark: View {
    var days: [TrendStop]
    var tone: Color

    var body: some View {
        Canvas { context, size in
            let known: [Double] = days.compactMap(\.value)
            guard let low = known.min(), let high = known.max() else { return }
            let step = size.width / CGFloat(days.count), spread = max(high - low, .ulpOfOne)
            let points: [CGPoint] = days.enumerated().compactMap { index, day in
                day.value.map {
                    let share: Double = high > low ? ($0 - low) / spread : 0.5
                    return CGPoint(x: (CGFloat(index) + 0.5) * step, y: 5 + (1 - share) * (size.height - 10))
                }
            }
            var line = Path()
            line.addLines(points)
            let isFew: Bool = days.count <= 7
            context.stroke(line, with: .color(isFew ? .quiet.opacity(0.7) : tone), style: .init(lineWidth: 2, lineCap: .round, lineJoin: .round))
            guard isFew || points.count == 1 else { return }
            for point in points {
                context.fill(Path(ellipseIn: CGRect(x: point.x - 4.5, y: point.y - 4.5, width: 9, height: 9)), with: .color(tone))
            }
        }
        .accessibilityHidden(true)
    }
}
