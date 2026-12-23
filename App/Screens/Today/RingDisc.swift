import ScreenData
import SwiftUI

/// The turning part of the ring: sixteen pieces, drawn once, on one disc. Turning only rotates it.
struct RingDisc: View {
    var ring: Ring
    var measure: Measure
    var layout: RingLayout
    var time: RingTime
    /// 1 when the bars have their full height.
    var grown: Double

    var body: some View {
        // Read here, so that a new day behind the window draws its piece, and a turn draws nothing.
        let _ = time.step
        Turning(time: time) {
            ZStack {
                ForEach(0..<RingLayout.pieces, id: \.self) { i in
                    PieceView(
                        piece: ring.piece(i, day: RingLayout.day(ofPiece: i, shown: time.stepStart), measure: measure),
                        color: measure.color, layout: layout, grown: grown)
                        .rotationEffect(.radians((Double(i) + 0.5) / Double(RingLayout.pieces) * 2 * .pi))
                }
            }
            .frame(width: layout.size, height: layout.size)
        }
    }
}

private struct Turning<Content: View>: View {
    var time: RingTime
    let content: Content

    init(time: RingTime, @ViewBuilder content: () -> Content) {
        self.time = time
        self.content = content()
    }

    var body: some View { content.rotationEffect(.radians(-RingLayout.angle(of: time.shown))) }
}

/// An hour and a half, drawn upright at the top of the ring; the frame's centre is the ring's.
private struct PieceView: View, Animatable {
    var piece: RingPiece
    var color: Color
    var layout: RingLayout
    var grown: Double

    nonisolated var animatableData: Double {
        get { grown }
        set { grown = newValue }
    }

    private static let angle = 2 * Double.pi / Double(RingLayout.pieces)

    var body: some View {
        let top = layout.outer + 3, bottom = (layout.sun - 4) * cos(Self.angle / 2)
        let width = 2 * (top * sin(Self.angle / 2) + 6)
        Canvas { context, size in
            context.translateBy(x: size.width / 2, y: top)
            draw(&context)
        }
        .frame(width: width, height: top - bottom)
        .offset(y: -(top + bottom) / 2)
    }

    /// The angle of a minute of this piece, clockwise from its middle.
    private func angle(_ minute: Double) -> Double { (minute / Double(RingLayout.pieceLength) - 0.5) * Self.angle }

    private func point(_ radius: Double, _ angle: Double) -> CGPoint { CGPoint(x: sin(angle) * radius, y: -cos(angle) * radius) }

    private func draw(_ context: inout GraphicsContext) {
        var bars = Path(), dots = Path()
        for (i, bar) in piece.bars.enumerated() {
            let a = angle(Double(i * 10 + 5))
            if let bar {
                bars.move(to: point(layout.inner, a))
                bars.addLine(to: point(layout.inner + layout.length(Double(bar)) * grown, a))
            } else {
                dots.move(to: point(layout.inner, a))
                dots.addLine(to: point(layout.inner + 1.5, a))
            }
        }
        let round = StrokeStyle(lineWidth: layout.barWidth, lineCap: .round)
        context.stroke(dots, with: .color(.faint), style: round)
        context.stroke(bars, with: .color(color), style: round)

        for part in piece.daylight { arc(&context, part, layout.sun, 2, Color.sun.opacity(0.8), overlap: 0) }
        for part in piece.sleep { arc(&context, part, layout.band, 9, part.kind.color, overlap: 0.4) }
        for part in piece.doing {
            arc(&context, part, layout.band, 9, .accent, overlap: 0.4)
            for (end, isEnd) in [(part.start, part.start > 0), (part.end, part.end < Double(RingLayout.pieceLength))] where isEnd {
                let place = point(layout.band, angle(end))
                context.fill(Path(ellipseIn: CGRect(x: place.x - 4.5, y: place.y - 4.5, width: 9, height: 9)), with: .color(.accent))
            }
        }
    }

    /// `overlap` minutes over the edges of the piece hide its seam.
    private func arc<Kind>(_ context: inout GraphicsContext, _ part: Stretch<Kind>, _ radius: Double, _ width: Double,
                           _ color: Color, overlap: Double) {
        let from = angle(part.start <= 0 ? -overlap : part.start)
        let to = angle(part.end >= Double(RingLayout.pieceLength) ? part.end + overlap : part.end)
        var path = Path()
        path.addArc(center: .zero, radius: radius, startAngle: .radians(from - .pi / 2), endAngle: .radians(to - .pi / 2),
                    clockwise: false)
        context.stroke(path, with: .color(color), lineWidth: width)
    }
}

/// Upright names of the hours, and the signs of nights and long activities. They are only moved.
struct RingNames: View {
    var time: RingTime
    var layout: RingLayout
    var words: Words
    var isSmall: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let font = UIFont.systemFont(ofSize: Self.points(isSmall, textSize), weight: .medium)
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                let name = words.hour(i * 3)
                HourName(time: time, layout: layout, minute: Double(i * 180), name: name, font: font,
                         size: (name as NSString).size(withAttributes: [.font: font]))
            }
        }
    }

    static func points(_ isSmall: Bool, _ textSize: DynamicTypeSize) -> CGFloat {
        (isSmall ? 11 : 12) + (textSize >= .xLarge ? 1 : 0)
    }
}

private struct HourName: View {
    var time: RingTime
    var layout: RingLayout
    var minute: Double
    var name: String
    var font: UIFont
    var size: CGSize

    var body: some View {
        let place = layout.namePlace(turn: RingLayout.turn(of: minute, shown: time.shown), width: size.width, height: size.height)
        let isShown = layout.showsName(x: place.x, y: place.y, width: size.width, height: size.height)
        Text(name).font(Font(font)).foregroundStyle(Color.ink2).fixedSize()
            .opacity(isShown ? 1 : 0).animation(.easeOut(duration: 0.15), value: isShown)
            .offset(x: place.x, y: place.y)
    }
}

struct RingSigns: View {
    var ring: Ring
    var time: RingTime
    var layout: RingLayout

    var body: some View {
        let _ = time.step
        ZStack {
            ForEach(ring.signs(near: time.stepStart), id: \.start) { SignView(time: time, layout: layout, sign: $0) }
        }
    }
}

private struct SignView: View {
    var time: RingTime
    var layout: RingLayout
    var sign: Stretch<Doing?>

    var body: some View {
        let place = layout.signPlace(middle: sign.middle, shown: time.shown)
        let turn = RingLayout.turn(of: sign.middle, shown: time.shown)
        ZStack {
            Circle().fill(Color.ground).frame(width: 22, height: 22)
            Image(systemName: sign.kind?.symbol ?? "moon").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.ink)
        }
        .opacity(place == nil ? 0 : 1).animation(.easeOut(duration: 0.15), value: place == nil)
        .offset(x: sin(turn) * layout.band, y: -cos(turn) * layout.band)
    }
}
