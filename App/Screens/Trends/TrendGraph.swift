import ScreenData
import SwiftUI

/// Where a day and a value lie in the graph.
struct TrendFrame {
    /// The width of the numbers beside it and the height of the dates below.
    static let axis: CGFloat = 42, foot: CGFloat = 24

    var from: Double, to: Double
    var low: Double, high: Double
    var size: CGSize

    var plot: CGRect { CGRect(x: 0, y: 0, width: size.width - Self.axis, height: size.height - Self.foot) }

    func x(_ day: Double) -> CGFloat { (day - from) / max(to - from, 0.01) * plot.width }
    func y(_ value: Double) -> CGFloat { plot.height - 4 - (value - low) / max(high - low, .ulpOfOne) * (plot.height - 12) }
    func day(at x: CGFloat) -> Double { from + x / max(plot.width, 1) * (to - from) }
}

/// A stretch of a measure's line, by day, week or month. Between two stretches it slides and grows, and one fineness fades
/// into the next.
struct TrendGraph: View, Animatable {
    var lines: TrendLines
    var months: [TrendMonth]
    var words: Words
    var from: Double, to: Double
    var low: Double, high: Double
    /// How much is seen of the line by day, by week and by month.
    var day: Double, week: Double, month: Double
    var ticks: [(value: Double, text: String)]

    nonisolated var animatableData: AnimatablePair<
        AnimatablePair<AnimatablePair<Double, Double>, AnimatablePair<Double, Double>>,
        AnimatablePair<Double, AnimatablePair<Double, Double>>
    > {
        get { .init(.init(.init(from, to), .init(low, high)), .init(day, .init(week, month))) }
        set {
            (from, to) = (newValue.first.first.first, newValue.first.first.second)
            (low, high) = (newValue.first.second.first, newValue.first.second.second)
            (day, week, month) = (newValue.second.first, newValue.second.second.first, newValue.second.second.second)
        }
    }

    private var measure: TrendMeasure { lines.course.measure }

    var body: some View {
        Canvas { context, size in
            let frame = TrendFrame(from: from, to: to, low: low, high: high, size: size)
            var plot = context
            plot.clip(to: Path(frame.plot))
            let layers: [(step: TrendStep, share: Double, length: Double)] = [(.day, day, 1), (.week, week, 7), (.month, month, 30.4)]
            // Points closer than this are only a smear, and the other fineness is nearly there.
            let seen = layers.filter { $0.share > 0.01 && frame.plot.width / (to - from) * $0.length >= 1.5 }
            for layer in seen { band(layer.step, layer.share, frame, in: plot) }
            scale(frame, in: context)
            for layer in seen {
                plot.opacity = layer.share
                draw(layer.step, layer.length, frame, in: plot)
            }
            for layer in seen where layer.share > 0.5 { name(layer.step, frame, in: context) }
            dates(frame, in: context)
        }
    }

    // MARK: Ground

    /// Where the points used to lie, a stretch for each run without a gap.
    private func band(_ step: TrendStep, _ share: Double, _ frame: TrendFrame, in context: GraphicsContext) {
        var context = context
        context.opacity = share
        var run: [(x: CGFloat, usual: ClosedRange<Double>)] = []
        func fill() {
            var path = Path()
            path.addLines(run.map { CGPoint(x: $0.x, y: frame.y($0.usual.upperBound)) }
                + run.reversed().map { CGPoint(x: $0.x, y: frame.y($0.usual.lowerBound)) })
            context.fill(path, with: .color(.raised))
            run = []
        }
        let stops: ArraySlice<TrendStop> = lines.stops(step, from: from, to: to, more: 1)
        for stop in stops {
            guard let usual = stop.usual else { fill(); continue }
            // The first and last points lie half a step inside; the band goes to the edge.
            if run.isEmpty { run.append((frame.x(Double(stop.days.lowerBound) - 0.5), usual)) }
            run.append((frame.x(stop.middle), usual))
            if stop.days == stops.last?.days { run.append((frame.x(Double(stop.days.upperBound) + 0.5), usual)) }
        }
        fill()
    }

    /// "Usual", where it is furthest from the line.
    private func name(_ step: TrendStep, _ frame: TrendFrame, in context: GraphicsContext) {
        let stops: ArraySlice<TrendStop> = lines.stops(step, from: from, to: to)
        guard let first = stops.first(where: { $0.usual != nil }), let usual = first.usual else { return }
        let x: CGFloat = max(frame.x(first.middle), 0) + 6
        let near: [CGFloat] = stops.filter { (x - 8...x + 50).contains(frame.x($0.middle)) }.compactMap { $0.value.map(frame.y) }
        let top: CGFloat = frame.y(usual.upperBound), bottom: CGFloat = frame.y(usual.lowerBound)
        let inside: [CGFloat] = bottom - top > 24 ? [top + 11, bottom - 11] : [top - 9, bottom + 9]
        let places: [CGFloat] = inside.filter { (8...frame.plot.height - 8).contains($0) }
        func room(_ y: CGFloat) -> CGFloat { near.map { abs($0 - y) }.min() ?? .infinity }
        guard let y = places.max(by: { room($0) < room($1) }), room(y) > 9 else { return }
        let title: String = measure == .load ? "Optimal" : "Usual"
        context.draw(Text(title).font(.system(size: 12)).foregroundStyle(Color.ink2), at: CGPoint(x: x, y: y), anchor: .leading)
    }

    private func scale(_ frame: TrendFrame, in context: GraphicsContext) {
        for tick in ticks {
            let y: CGFloat = frame.y(tick.value)
            guard (4...frame.plot.height).contains(y) else { continue }
            context.fill(Path(CGRect(x: 0, y: y - 0.25, width: frame.plot.width, height: 0.5)), with: .color(.hair))
            context.draw(Text(tick.text).font(.system(size: 12)).monospacedDigit().foregroundStyle(Color.ink3),
                         at: CGPoint(x: frame.size.width, y: y), anchor: .trailing)
        }
    }

    /// Weekdays or Mondays, months or years, as many as have room.
    private func dates(_ frame: TrendFrame, in context: GraphicsContext) {
        let length: Double = to - from
        var marks: [(day: Double, text: String)] = []
        if length <= 45 {
            let days = Int(from.rounded(.up))...Int(to.rounded(.down))
            let shown: [Int] = days.filter { length <= 8 || Days.monday($0) == $0 }
            marks = shown.map { (Double($0) - 0.5, length <= 8 ? words.shortWeekday($0) : words.date($0)) }
        } else {
            let isYears: Bool = length > 800
            let step: Int = [1, 2, 3, 6, 12, 24, 48].first {
                (!isYears || $0 >= 12) && frame.plot.width * 30.4 * CGFloat($0) / length >= 38
            } ?? 48
            for month in months where month.id % step == 0 && Double(month.days.lowerBound) >= from {
                marks.append((Double(month.days.lowerBound) - 0.5,
                              isYears || month.isJanuary ? "\(month.year)" : words.month(month.days.lowerBound)))
            }
        }
        for mark in marks {
            let x: CGFloat = frame.x(mark.day)
            guard x >= -1, x < frame.plot.width - 14 else { continue }
            context.draw(Text(mark.text).font(.system(size: 12)).foregroundStyle(Color.ink3),
                         at: CGPoint(x: max(x, 0), y: frame.size.height), anchor: .bottomLeading)
        }
    }

    // MARK: Line and bars

    private func draw(_ step: TrendStep, _ length: Double, _ frame: TrendFrame, in context: GraphicsContext) {
        let stops: ArraySlice<TrendStop> = lines.stops(step, from: from, to: to, more: 2)
        if measure.isBar || measure == .energy {
            let width: CGFloat = min(max(frame.plot.width / (to - from) * length * 0.62, 1), 22)
            for stop in stops {
                guard let value = stop.value else { continue }
                let top: CGFloat = frame.y(value), foot: CGFloat = measure.isBar ? frame.plot.height : frame.y(stop.lowest ?? value)
                let bar = CGRect(x: frame.x(stop.middle) - width / 2, y: top, width: width, height: max(foot - top, 3))
                context.fill(Path(roundedRect: bar, cornerRadius: min(width / 2, 4)), with: .color(measure.tone))
            }
            return
        }
        // Days without the watch part the line; dots lead over them.
        var runs: [[CGPoint]] = [], isOpen = false
        for stop in stops {
            guard let value = stop.value else { isOpen = false; continue }
            let point = CGPoint(x: frame.x(stop.middle), y: frame.y(value))
            if isOpen { runs[runs.count - 1].append(point) } else { runs.append([point]) }
            isOpen = true
        }
        let style = StrokeStyle(lineWidth: 2.25, lineCap: .round, lineJoin: .round)
        for (index, run) in runs.enumerated() {
            if index > 0, let end = runs[index - 1].last {
                var bridge = Path()
                bridge.addLines([end, run[0]])
                context.stroke(bridge, with: .color(.ink3), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [0.1, 6], dashPhase: -6))
            }
            guard run.count > 1 else {
                context.fill(Path(ellipseIn: CGRect(x: run[0].x - 2.5, y: run[0].y - 2.5, width: 5, height: 5)), with: .color(measure.tone))
                continue
            }
            let line: Path = Self.curve(run)
            var area = line
            area.addLine(to: CGPoint(x: run[run.count - 1].x, y: frame.plot.height))
            area.addLine(to: CGPoint(x: run[0].x, y: frame.plot.height))
            context.fill(area, with: .linearGradient(Gradient(colors: [measure.tone.opacity(0.2), measure.tone.opacity(0)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: frame.plot.height)))
            context.stroke(line, with: .color(measure.tone), style: style)
        }
    }

    /// A soft line through all points that never swings beyond them (Fritsch and Carlson).
    private static func curve(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.move(to: points[0])
        func slope(_ i: Int) -> CGFloat { (points[i + 1].y - points[i].y) / max(points[i + 1].x - points[i].x, 0.001) }
        var before: CGFloat = slope(0), lean: CGFloat = before
        for i in 1..<points.count {
            let after: CGFloat = i + 1 < points.count ? slope(i) : before
            let next: CGFloat = before * after <= 0 ? 0 : 2 * before * after / (before + after)
            let third: CGFloat = (points[i].x - points[i - 1].x) / 3
            path.addCurve(to: points[i],
                          control1: CGPoint(x: points[i - 1].x + third, y: points[i - 1].y + lean * third),
                          control2: CGPoint(x: points[i].x - third, y: points[i].y - next * third))
            (before, lean) = (after, next)
        }
        return path
    }
}

/// All years of one measure, small, and the stretch that is open above. A finger takes the stretch along.
struct TrendOverview: View {
    var history: TrendHistory
    var lines: TrendLines
    var words: Words
    /// The first month of the stretch, between two months while a finger moves it, and how many there are.
    var place: Double
    var count: Int
    var move: (Double) -> Void
    var end: () -> Void
    @State private var width: CGFloat = 343
    /// From the start of the stretch to the finger, in months.
    @State private var grip: Double?

    var body: some View {
        let column: CGFloat = width / CGFloat(history.months.count)
        TrendSmallLine(history: history, lines: lines)
            .background(alignment: .leading) {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.raised)
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.edge))
                    .frame(width: max(column * CGFloat(count), 6))
                    .offset(x: column * place)
            }
            .frame(height: 44)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .contentShape(.rect)
            .gesture(Scrub(move: { drag($0.x / column) }, end: { grip = nil; end() }))
            .onTapGesture { move(held($0.x / column - Double(count) / 2)); end() }
            .accessibilityElement()
            .accessibilityLabel("Dates").accessibilityValue(spoken)
            .accessibilityAdjustableAction { move(held(place + ($0 == .increment ? 1 : -1))); end() }
    }

    /// A finger beside the stretch brings it there first.
    private func drag(_ finger: Double) {
        if grip == nil {
            let inside: Double = finger - place
            grip = (-0.5...Double(count) + 0.5).contains(inside) ? inside : Double(count) / 2
        }
        move(held(finger - (grip ?? 0)))
    }

    private func held(_ place: Double) -> Double { min(max(place, 0), Double(history.months.count - count)) }

    private var spoken: String {
        let first = Int(place.rounded()), last: Int = min(first + count, history.months.count) - 1
        return first == last ? words.title(of: first, in: history)
            : "\(words.name(of: first, in: history)) to \(words.name(of: last, in: history))"
    }
}

/// Drawn once, a point for each month.
private struct TrendSmallLine: View {
    var history: TrendHistory
    var lines: TrendLines

    var body: some View {
        Canvas { context, size in
            let stops: [TrendStop] = lines[.month], values: [Double] = stops.compactMap(\.value)
            guard let low = values.min(), let high = values.max() else { return }
            let column: CGFloat = size.width / CGFloat(history.months.count), spread: Double = max(high - low, .ulpOfOne)
            var path = Path(), isOpen = false
            for stop in stops {
                guard let value = stop.value else { isOpen = false; continue }
                let point = CGPoint(x: history.place(of: stop.middle) * column, y: 9 + (1 - (value - low) / spread) * (size.height - 18))
                if isOpen { path.addLine(to: point) } else { path.move(to: point) }
                isOpen = true
            }
            context.stroke(path, with: .color(lines.course.measure.tone), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }
}
