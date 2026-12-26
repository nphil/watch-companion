import ScreenData
import SwiftUI

/// Heart, pace, height and the rest along the way, one under the other. One finger place for all of them.
struct ActivityStrips: View {
    var page: ActivityPage
    var words: Words
    /// The finger's place, 0 to 1, or nil.
    var share: Double?
    /// The finger is at a place, or has left.
    var move: (Double?) -> Void
    var tap: (Double) -> Void

    var body: some View {
        VStack(spacing: 14) {
            ForEach(page.strips) { strip in
                StripView(strip: strip, breaks: page.breaks, doing: page.row.doing, words: words, share: share,
                          move: move, tap: tap)
            }
        }
    }
}

private struct StripView: View {
    var strip: Strip
    var breaks: [Double]
    var doing: Doing
    var words: Words
    var share: Double?
    var move: (Double?) -> Void
    var tap: (Double) -> Void

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(strip.kind.name(doing)).foregroundStyle(Color.ink2)
                Spacer(minLength: 8)
                Text(share.flatMap(strip.value).map(written) ?? " ").fontWeight(.semibold).foregroundStyle(Color.ink)
            }
            .font(.subheadline).monospacedDigit().lineLimit(1).titleSize()
            StripPlot(strip: strip, breaks: breaks, doing: doing, words: words, share: share, move: move, tap: tap)
                .frame(height: 96)
        }
        .stripAccessibility(strip, doing: doing, words: words, share: share, tap: tap)
    }

    private func written(_ value: Double) -> String { strip.kind.written(value, doing, words) }
}

extension View {
    /// Read out as one thing, and moved along like the ring.
    func stripAccessibility(_ strip: Strip, doing: Doing, words: Words, share: Double?,
                            tap: @escaping (Double) -> Void) -> some View {
        func written(_ value: Double) -> String { strip.kind.written(value, doing, words) }
        return accessibilityElement(children: .ignore)
            .accessibilityLabel(strip.kind.name(doing))
            .accessibilityValue(share.flatMap(strip.value).map(written)
                ?? "\(written(strip.low)) to \(written(strip.high))")
            .accessibilityAdjustableAction { direction in
                tap(min(max((share ?? 0) + (direction == .increment ? 0.02 : -0.02), 0), 1))
            }
    }
}

/// The line of one strip with its scale, and the finger's place on it.
struct StripPlot: View {
    var strip: Strip
    var breaks: [Double]
    var doing: Doing
    var words: Words
    var share: Double?
    var move: (Double?) -> Void
    var tap: (Double) -> Void
    /// Pace in its colours, as the way on the full map has it.
    var isShaded = false

    var body: some View {
        GeometryReader { space in
            let width = max(space.size.width, 1)
            ZStack(alignment: .topLeading) {
                StripCurve(strip: strip, breaks: breaks, isShaded: isShaded).equatable()
                VStack(alignment: .leading) {
                    Text(written(strip.high))
                    Spacer(minLength: 0)
                    if written(strip.low) != written(strip.high) { Text(written(strip.low)) }
                }
                .font(.system(size: 11)).foregroundStyle(Color.ink3).monospacedDigit().fixedPlaceSize()
                if let share {
                    Capsule().fill(Color.ink).frame(width: 2, height: space.size.height)
                        .offset(x: share * width - 1)
                }
            }
            .contentShape(.rect)
            .gesture(Scrub(move: { move(min(max($0.x / width, 0), 1)) }, end: { move(nil) }))
            .onTapGesture { tap(min(max($0.x / width, 0), 1)) }
        }
    }

    private func written(_ value: Double) -> String { strip.kind.written(value, doing, words) }
}

extension Strip.Kind {
    func name(_ doing: Doing) -> String {
        switch self {
        case .heart: "Heart rate"
        case .speed: doing == .cycling ? "Speed" : "Pace"
        case .height: "Elevation"
        case .cadence: "Cadence"
        case .power: "Power"
        case .temperature: "Temperature"
        }
    }

    func written(_ value: Double, _ doing: Doing, _ words: Words) -> String {
        switch self {
        case .heart: "\(Int(value.rounded())) bpm"
        case .speed: doing == .cycling ? words.speed(value) : words.pace(value)
        case .height: words.height(value)
        case .cadence: "\(Int(value.rounded())) \(doing == .cycling ? "rpm" : "spm")"
        case .power: "\(Int(value.rounded())) W"
        case .temperature: words.temperature(value)
        }
    }
}

/// The colour of a shade of the way, the same in a graph and on a map: the effort, or pace from quiet to accent.
enum WayShade {
    static func color(_ kind: Strip.Kind, _ shade: Int) -> Color {
        kind == .speed
            ? Color.quiet.mix(with: .accent, by: Double(shade) / Double(ActivityPage.paceShades - 1))
            : (Effort(rawValue: shade) ?? .easy).color
    }
}

/// The line itself. A finger on it changes nothing about it.
private struct StripCurve: View, Equatable {
    var strip: Strip
    var breaks: [Double]
    var isShaded: Bool

    var body: some View {
        let shades = isShaded ? ActivityPage.shades(of: strip) : []
        Canvas { context, size in
            let span = max(strip.scale.upperBound - strip.scale.lowerBound, .leastNonzeroMagnitude)
            let count = strip.values.count
            func point(_ i: Int, _ value: Float) -> CGPoint {
                // The labels at the scale stand above and below the line.
                let share = min(max((Double(value) - strip.scale.lowerBound) / span, 0), 1)
                return CGPoint(x: (Double(i) + 0.5) / Double(count) * size.width, y: 16 + (1 - share) * (size.height - 32))
            }
            let gaps = breaks.map { $0 * size.width }
            var paths = [Effort: Path]()
            var line = Path(), ground = Path()
            var last: CGPoint?, first: CGPoint?
            func closeGround() {
                guard let first, let last else { return }
                ground.addLine(to: CGPoint(x: last.x, y: size.height))
                ground.addLine(to: CGPoint(x: first.x, y: size.height))
                ground.closeSubpath()
            }
            for i in 0..<count {
                guard let value = strip.values[i] else {
                    closeGround()
                    (last, first) = (nil, nil)
                    continue
                }
                let here = point(i, value)
                if let from = last, !gaps.contains(where: { $0 > from.x - 1.5 && $0 < here.x + 1.5 }) {
                    if strip.efforts.isEmpty {
                        line.addLine(to: here)
                    } else {
                        paths[strip.efforts[i], default: Path()].addLines([from, here])
                    }
                    ground.addLine(to: here)
                } else {
                    closeGround()
                    first = here
                    line.move(to: here)
                    ground.move(to: here)
                }
                last = here
            }
            closeGround()
            let style = StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
            if strip.kind == .height {
                let air = Gradient(colors: [Color.steady.opacity(0.3), Color.steady.opacity(0.04)])
                context.fill(ground, with: .linearGradient(air, startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            }
            if !paths.isEmpty {
                for (effort, path) in paths { context.stroke(path, with: .color(effort.color), style: style) }
            } else if isShaded, strip.kind == .speed {
                let stops = shades.enumerated().map { i, shade in
                    Gradient.Stop(color: WayShade.color(.speed, shade), location: (Double(i) + 0.5) / Double(count))
                }
                context.stroke(line, with: .linearGradient(Gradient(stops: stops), startPoint: .zero,
                                                           endPoint: CGPoint(x: size.width, y: 0)), style: style)
            } else if strip.slopes.count > 1 {
                let stops = strip.slopes.enumerated().map { i, slope in
                    Gradient.Stop(color: Effort(slope: slope).color, location: (Double(i) + 0.5) / Double(count))
                }
                context.stroke(line, with: .linearGradient(Gradient(stops: stops), startPoint: .zero,
                                                           endPoint: CGPoint(x: size.width, y: 0)), style: style)
            } else {
                context.stroke(line, with: .color(.quiet), style: style)
            }
        }
    }
}
