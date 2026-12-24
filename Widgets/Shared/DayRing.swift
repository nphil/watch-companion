import Glance
import ScreenData
import SwiftUI
import WidgetKit

extension WidgetRenderingMode {
    /// iOS colours the widget itself: tinted, clear, on the Lock Screen. Only how bright something is counts then.
    var isPlain: Bool { self != .fullColor }
}

/// The ring of Today, small: the day behind the mark, last night on its band. Drawn for one moment, it does not turn.
struct DayRing: View {
    var glance: Glance
    var now: Double
    /// The value is hidden while the iPhone is locked, and so is the day.
    var isHidden = false

    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        GeometryReader { space in
            let side: CGFloat = min(space.size.width, space.size.height)
            let drawing = DayRingDrawing(glance: glance, now: now, size: side, isPlain: mode.isPlain, isHidden: isHidden)
            ZStack {
                Canvas { context, _ in drawing.bars(&context) }.widgetAccentable()
                Canvas { context, _ in drawing.rest(&context) }
                window(drawing.layout)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }

    /// The round window, as on Today: it covers where the day behind meets the hours ahead, and names the number.
    private func window(_ layout: RingLayout) -> some View {
        let size: CGFloat = layout.window * 2
        let measure: Measure = glance.main?.measure ?? .energy
        return ZStack {
            Circle().fill(mode.isPlain ? Color.white.opacity(0.14) : Color.raised)
            Image(systemName: measure.symbol).font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(mode.isPlain ? Color.white : measure.color).widgetAccentable()
        }
        .frame(width: size, height: size)
        .offset(x: layout.windowPlace, y: -layout.windowPlace)
    }
}

private struct DayRingDrawing {
    var glance: Glance
    var now: Double
    var layout: RingLayout
    var isPlain: Bool
    var isHidden: Bool

    init(glance: Glance, now: Double, size: Double, isPlain: Bool, isHidden: Bool) {
        // The window stands out of the ring by six points.
        (self.glance, self.now, layout) = (glance, now, RingLayout(size: size - 6))
        (self.isPlain, self.isHidden) = (isPlain, isHidden)
    }

    private var bandWidth: Double { max(layout.size * 0.034, 4) }
    private var band: Double { layout.inner - bandWidth - 1.5 }

    /// The middle of the ring, and nothing where the window is.
    private func place(_ context: inout GraphicsContext) {
        context.translateBy(x: layout.radius + 3, y: layout.radius + 3)
        let reach = layout.window + layout.size * 0.03
        let bite = CGRect(x: layout.windowPlace - reach, y: -layout.windowPlace - reach, width: reach * 2, height: reach * 2)
        context.clip(to: Path(ellipseIn: bite), options: .inverse)
    }

    private func point(_ radius: Double, _ minute: Double) -> CGPoint {
        let angle = RingLayout.turn(of: minute, shown: now)
        return CGPoint(x: sin(angle) * radius, y: -cos(angle) * radius)
    }

    func bars(_ context: inout GraphicsContext) {
        guard let bars = glance.bars else { return }
        place(&context)
        var tall = Path(), dots = Path()
        // Every bar of the ring, also those after the last reading: a dot says that nothing was read.
        let first = Int(((now - Glance.past - bars.start) / Glance.Bars.length).rounded(.up))
        let last = Int(((now - bars.start) / Glance.Bars.length).rounded(.down))
        for index in first..<max(last, first) {
            let minute = bars.start + (Double(index) + 0.5) * Glance.Bars.length
            let height: Double? = isHidden ? nil : bars[index]
            if let height {
                tall.move(to: point(layout.inner, minute))
                tall.addLine(to: point(layout.inner + layout.length(height), minute))
            } else {
                dots.move(to: point(layout.inner, minute))
                dots.addLine(to: point(layout.inner + 1, minute))
            }
        }
        let width = max(2.4, layout.outer * 2 * .pi / 72 * 0.5)
        let style = StrokeStyle(lineWidth: width, lineCap: .round)
        context.stroke(dots, with: .color(isPlain ? .white.opacity(0.3) : .faint), style: style)
        context.stroke(tall, with: .color(isPlain ? .white : bars.measure.color), style: style)
    }

    func rest(_ context: inout GraphicsContext) {
        place(&context)
        if !isHidden {
            if case .slept(let night) = glance.night { sleep(night, &context) }
            for part in glance.doing where part.count == 2 {
                line(&context, part[0], part[1], .color(isPlain ? .white : .accent))
            }
        }
        var mark = Path()
        mark.move(to: CGPoint(x: 0, y: -layout.outer - 1))
        mark.addLine(to: CGPoint(x: 0, y: -band + bandWidth))
        context.stroke(mark, with: .color(isPlain ? .white : .ink), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
    }

    private func sleep(_ night: NightOfDay.Slept, _ context: inout GraphicsContext) {
        guard !isPlain else { return line(&context, night.start, night.end, .color(.white.opacity(0.5))) }
        // The colours begin an hour early: where a round of colours closes there is an edge.
        let zero = night.start - 60
        let stops = night.tints(softness: 14, leastAwake: 15).map { tint in
            Gradient.Stop(color: tint.stage.color, location: (tint.minute - zero) / 1440)
        }
        let angle: Angle = .radians(RingLayout.turn(of: zero, shown: now) - .pi / 2)
        line(&context, night.start, night.end, .conicGradient(Gradient(stops: stops), center: .zero, angle: angle))
    }

    private func line(_ context: inout GraphicsContext, _ start: Double, _ end: Double, _ shading: GraphicsContext.Shading) {
        let cap = bandWidth / 2 / band / (2 * .pi) * 1440
        let from = max(start, now - Glance.past) + cap, to = min(end, now) - cap
        guard to > from else { return }
        var path = Path()
        path.addArc(center: .zero, radius: band, startAngle: .radians(RingLayout.turn(of: from, shown: now) - .pi / 2),
                    endAngle: .radians(RingLayout.turn(of: to, shown: now) - .pi / 2), clockwise: false)
        context.stroke(path, with: shading, style: StrokeStyle(lineWidth: bandWidth, lineCap: .round))
    }
}
