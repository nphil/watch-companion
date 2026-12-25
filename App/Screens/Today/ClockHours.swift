import ScreenData
import SwiftUI

/// The hours around a clock: a bar for each stretch, dots where nothing was read, and inside them the night and what was
/// done. All of it is drawn for one moment, so nothing of another moment can be left over.
struct ClockHours {
    var ring: Ring
    var measure: Measure
    var face: ClockFace
    var theme: Theme
    /// The moment at the mark.
    var shown: Double
    /// 1 when the bars have their full height.
    var grown = 1.0
    /// In a picture as small as a stamp: bars alone.
    var isSmall = false

    /// Shares of the radius.
    static let inner = 0.815, outer = 0.985, band = 0.785

    func draw(_ context: inout GraphicsContext, radius: Double) {
        bars(context, radius)
        guard !isSmall else { return }
        let width = max(5, radius * 0.036), cap = width / 2 / (Self.band * radius) * dial.span / (2 * .pi)
        let from = shown - dial.reach
        var signs: [(minute: Double, symbol: String)] = []
        for night in ring.nights(from: from, to: shown) {
            guard let part = dial.visible(from: night.start, to: night.end, shown: shown, cap: cap) else { continue }
            band(context, radius, part, width, colors(of: night))
            if part.upperBound - part.lowerBound > 90 { signs.append(((part.lowerBound + part.upperBound) / 2, "moon")) }
        }
        for doing in ring.doing(from: from, to: shown) {
            guard let part = dial.visible(from: doing.start, to: doing.end, shown: shown, cap: cap) else { continue }
            band(context, radius, part, width, .color(theme.color(.accent)))
            if part.upperBound - part.lowerBound > 60 { signs.append(((part.lowerBound + part.upperBound) / 2, doing.kind.symbol)) }
        }
        for sign in signs { self.sign(context, sign.symbol, point(Self.band * radius, sign.minute)) }
    }

    private var dial: Dial { face.dial }

    private func point(_ r: Double, _ minute: Double) -> CGPoint {
        let angle = dial.angle(of: minute, shown: shown)
        return CGPoint(x: sin(angle) * r, y: -cos(angle) * r)
    }

    // MARK: Bars

    /// Bars of the same strength are one path: some ten strokes for the whole ring instead of 144.
    private func bars(_ context: GraphicsContext, _ radius: Double) {
        let foot = Self.inner * radius, deep = (Self.outer - Self.inner) * radius
        let width = max(isSmall ? 1 : 2, 2 * .pi * foot / Double(dial.bars) * face.barWidth)
        let cap = face.hasRoundBars ? width / 2 : 0
        var strokes: [Int: Path] = [:], dots = Path(), unlit = Path()
        func add(_ minute: Double, _ from: Double, _ to: Double, _ strength: Double) {
            let key = Int((strength * 24).rounded())
            strokes[key, default: Path()].addLines([point(from, minute), point(to, minute)])
        }
        for index in 0..<dial.bars {
            let bar = dial.bar(index, shown: shown), middle = (Double(index) + 0.5) * dial.step
            guard let bar, let height = ring.height(measure, from: bar.start, to: min(bar.start + dial.step, shown + 1)) else {
                // Places on the wheel are counted from midnight, on the clock from twelve.
                let at = point(foot + 1.5, bar.map { $0.start + dial.step / 2 } ?? middle)
                dots.addEllipse(in: CGRect(x: at.x - 1.3, y: at.y - 1.3, width: 2.6, height: 2.6))
                continue
            }
            let minute = bar.start + dial.step / 2, tall = min(max(height, 0), 1) * grown * bar.growth
            if let lights = face.lights, !isSmall {
                let one = deep / Double(lights), lit = max(1, Int((tall * Double(lights) + 0.15).rounded(.up)))
                for i in 0..<lights {
                    let from = foot + Double(i) * one, to = from + one - 2.2
                    if i < lit {
                        add(minute, from, to, bar.strength)
                    } else {
                        unlit.addLines([point(from, minute), point(to, minute)])
                    }
                }
            } else {
                add(minute, foot + cap, foot + cap + max(0.5, tall * (deep - cap * 2)), bar.strength)
            }
        }
        if !isSmall { context.fill(dots, with: .color(theme.faint)) }
        let color = theme.color(Theme.Role(measure)), isRound = face.hasRoundBars && face.lights == nil
        let style = StrokeStyle(lineWidth: width, lineCap: isRound ? .round : .butt)
        context.stroke(unlit, with: .color(color.opacity(0.14)), style: style)
        for (key, path) in strokes { context.stroke(path, with: .color(color.opacity(Double(key) / 24)), style: style) }
    }

    // MARK: The band

    private func band(_ context: GraphicsContext, _ radius: Double, _ part: ClosedRange<Double>, _ width: Double,
                      _ shading: GraphicsContext.Shading) {
        let from = dial.angle(of: part.lowerBound, shown: shown) - .pi / 2
        let long = (part.upperBound - part.lowerBound) / dial.span * 2 * .pi
        let arc = Path { path in
            path.addArc(center: .zero, radius: Self.band * radius, startAngle: .radians(from), endAngle: .radians(from + long),
                        clockwise: false)
        }
        context.stroke(arc, with: shading, style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    /// They begin a little early: where a round of colours closes there is an edge.
    private func colors(of night: RingNight) -> GraphicsContext.Shading {
        let zero = max(night.start, shown - dial.reach) - 20
        let stops = night.tints.map { tint in
            Gradient.Stop(color: theme.color(Theme.Role(tint.stage)), location: (tint.minute - zero) / dial.span)
        }
        // A gradient takes places from 0 to 1 only: what lies before the gap has been swept over.
        var inside = stops.filter { $0.location >= 0 && $0.location <= 1 }
        if let before = stops.last(where: { $0.location < 0 }) { inside.insert(.init(color: before.color, location: 0), at: 0) }
        return .conicGradient(Gradient(stops: inside), center: .zero, angle: .radians(dial.angle(of: zero, shown: shown) - .pi / 2))
    }

    private func sign(_ context: GraphicsContext, _ symbol: String, _ at: CGPoint) {
        context.fill(ClockFace.circle(11, at), with: .color(theme.color(.ground)))
        var picture = context.resolve(Image(systemName: symbol))
        picture.shading = .color(theme.color(.ink))
        let scale = 13 / max(picture.size.width, picture.size.height, 1)
        let size = CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
        context.draw(picture, in: CGRect(x: at.x - size.width / 2, y: at.y - size.height / 2,
                                         width: size.width, height: size.height))
    }
}

extension Theme.Role {
    init(_ measure: Measure) {
        self = switch measure {
        case .heart: .heart
        case .energy: .energy
        case .stress: .stress
        case .steps: .accent
        }
    }

    init(_ stage: SleepStage) {
        self = switch stage {
        case .awake: .awake
        case .light: .light
        case .dreaming: .dreaming
        case .deep: .deep
        }
    }
}
