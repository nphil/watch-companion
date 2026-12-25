import ScreenData
import SwiftUI

/// The open stretch, the one before it and the same a year before, on one track with the usual behind them.
struct TrendCompare: View {
    var course: TrendCourse
    var periods: [TrendPeriod]
    var usual: ClosedRange<Double>?
    var titles: (TrendPeriod.Kind) -> String
    var words: Words
    var width: CGFloat
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if periods.count > 1 {
            let scale: ClosedRange<Double> = course.scale(periods, usual: usual)
            let isStacked: Bool = textSize > .xLarge
            let track: CGFloat = isStacked ? width : min(max(width - 212, 108), 180)
            VStack(spacing: isStacked ? 8 : 0) {
                ForEach(periods) { period in
                    row(period, scale, track, isStacked)
                }
            }
            .background(alignment: .topTrailing) {
                if !isStacked { lane(scale, track).padding(.trailing, TrendRow.value) }
            }
            .padding(.top, 22)
        }
    }

    @ViewBuilder
    private func row(_ period: TrendPeriod, _ scale: ClosedRange<Double>, _ track: CGFloat, _ isStacked: Bool) -> some View {
        let name = Text(titles(period.kind)).foregroundStyle(Color.ink)
        let figure = words.text(period.value, lowest: period.lowest, of: course.measure, unit: .caption)
            .fontWeight(.semibold).monospacedDigit().foregroundStyle(Color.ink)
        Group {
            if isStacked {
                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { name; Spacer(minLength: 0); figure }.lineLimit(1)
                        VStack(alignment: .leading, spacing: 2) { name; figure }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    mark(period, scale, track).background { lane(scale, track) }
                }
            } else {
                HStack(spacing: 0) {
                    name.lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading)
                    mark(period, scale, track)
                    figure.lineLimit(1).minimumScaleFactor(0.75).frame(width: TrendRow.value, alignment: .trailing)
                }
            }
        }
        .font(.callout)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(titles(period.kind))
        .accessibilityValue(words.spoken(period.value, lowest: period.lowest, of: course.measure))
    }

    private func mark(_ period: TrendPeriod, _ scale: ClosedRange<Double>, _ track: CGFloat) -> some View {
        let isShown: Bool = periods.first?.kind == period.kind
        let end: CGFloat = x(period.value, scale, track), start: CGFloat = period.lowest.map { x($0, scale, track) } ?? end
        let size: CGFloat = isShown ? 12 : 9
        return Capsule().fill(isShown ? course.measure.tone : .quiet)
            .frame(width: end - start + size, height: size)
            .offset(x: start - size / 2)
            .frame(width: track, height: 44, alignment: .leading)
    }

    @ViewBuilder
    private func lane(_ scale: ClosedRange<Double>, _ track: CGFloat) -> some View {
        if let usual {
            let from: CGFloat = x(usual.lowerBound, scale, track), to: CGFloat = x(usual.upperBound, scale, track)
            RoundedRectangle(cornerRadius: min(12, (to - from) / 2), style: .continuous).fill(Color.raised)
                .frame(width: to - from).offset(x: from).frame(width: track, alignment: .leading)
        }
    }

    private func x(_ value: Double, _ scale: ClosedRange<Double>, _ track: CGFloat) -> CGFloat {
        8 + (value - scale.lowerBound) / (scale.upperBound - scale.lowerBound) * (track - 16)
    }
}

/// What the average is made of: the stages of a night, or the sports of a week.
struct TrendPartList: View {
    var measure: TrendMeasure
    var parts: [TrendPart]
    var words: Words
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let whole: Double = max(parts.map { max($0.value, $0.usual ?? 0) }.max() ?? 1, 1)
        VStack(spacing: 0) {
            ForEach(parts) { part in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: 4).fill(part.kind.color).frame(width: 12, height: 12)
                    Text(part.kind.title).lineLimit(1).minimumScaleFactor(0.8)
                        .frame(width: textSize.isAccessibilitySize ? nil : 88, alignment: .leading)
                    if textSize.isAccessibilitySize { Spacer(minLength: 0) } else { bar(part, whole) }
                    words.text(part.value, of: measure, unit: .caption).fontWeight(.semibold).monospacedDigit()
                        .lineLimit(1).fixedSize().frame(minWidth: TrendRow.value, alignment: .trailing)
                }
                .font(.callout).foregroundStyle(Color.ink).frame(minHeight: 44)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(part.kind.title)
                .accessibilityValue(words.spoken(part.value, of: measure)
                    + (part.usual.map { ", usual \(words.spoken($0, of: measure))" } ?? ""))
            }
        }
    }

    private func bar(_ part: TrendPart, _ whole: Double) -> some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4).fill(part.kind.color)
                    .frame(width: max(part.value / whole * space.size.width, 3), height: 10)
                if let usual = part.usual {
                    Capsule().fill(Color.ink).frame(width: 2, height: 18).offset(x: usual / whole * space.size.width - 1)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }
}
