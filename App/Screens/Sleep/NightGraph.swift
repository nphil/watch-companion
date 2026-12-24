import ScreenData
import SwiftUI

/// The night as one soft line with a breath of its colour above it. With a moment held, its stretch keeps the full
/// colour of its stage and the rest steps back.
struct NightGraph: View {
    enum Size { case row, page }

    var night: NightOfDay.Slept
    var size = Size.row
    var held: Double?
    /// One colour for the whole line, where iOS colours a widget.
    var tone: Color?

    @State private var last = LastDrawing()
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        GeometryReader { space in
            let drawing = last.drawing(of: night, size, in: space.size)
            let stretch = held.flatMap { minute in night.stages.last { $0.start <= minute } }
            let dimmed = contrast == .increased ? 0.6 : 0.42
            ZStack(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    NightLine(drawing: drawing, stage: nil, tone: tone).equatable().opacity(held == nil ? 1 : dimmed)
                    if let stretch {
                        NightLine(drawing: drawing, stage: stretch.kind).equatable()
                            .mask(alignment: .topLeading) { window(on: stretch, drawing) }
                            .animation(isStill ? nil : .spring(response: 0.2, dampingFraction: 1), value: stretch.start)
                            .transition(.opacity)
                    }
                }
                .mask { SoftEnds(share: drawing.fade) }
                if let held {
                    Capsule().fill(Color.ink).frame(width: 3.5, height: 23)
                        .background { Capsule().fill(Color.ground).padding(-2) }
                        .offset(x: drawing.x(held) - 1.75, y: drawing.y(held) - 14)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: isStill ? 0.1 : 0.18), value: held == nil)
        }
        .accessibilityHidden(true)
    }

    /// What of the bright line shows, with soft sides.
    private func window(on stretch: Stretch<SleepStage>, _ drawing: NightDrawing) -> some View {
        let from = drawing.x(stretch.start), to = drawing.x(stretch.end), soft = 3.0
        return HStack(spacing: 0) {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: soft)
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: soft)
        }
        .frame(width: max(to - from, 1) + 2 * soft).offset(x: from - soft)
    }
}

/// One night at one size, ready to draw.
struct NightDrawing: Equatable {
    var night: NightOfDay.Slept
    var kind: NightGraph.Size
    var size: CGSize
    var curve: NightCurve

    init(_ night: NightOfDay.Slept, _ kind: NightGraph.Size, _ size: CGSize) {
        (self.night, self.kind, self.size) = (night, kind, size)
        curve = NightCurve(night, width: size.width, softness: kind == .page ? 9.5 : 7.6)
    }

    static func == (a: Self, b: Self) -> Bool { a.size == b.size && a.kind == b.kind && a.night == b.night }

    var width: Double { kind == .page ? 3.6 : 3 }
    /// The share of the width in which the line comes and goes.
    var fade: Double { min((kind == .page ? 14 : 11) / max(size.width, 1), 0.5) }

    private func share(_ minute: Double) -> Double { (minute - night.start) / max(night.end - night.start, 1) }
    private func height(_ depth: Double) -> Double { min(depth * size.height, size.height - width / 2) }
    func x(_ minute: Double) -> Double { share(minute) * size.width }
    func y(_ minute: Double) -> Double { height(curve.depth(at: share(minute))) }

    var line: Path {
        let step = size.width / Double(curve.depths.count - 1)
        var path = Path()
        path.addLines(curve.depths.enumerated().map { CGPoint(x: Double($0.offset) * step, y: height($0.element)) })
        return path
    }

    /// The colours of the stages along the line.
    var colors: Gradient {
        let soft = (kind == .page ? 9.0 : 7) / max(size.width, 1) * (night.end - night.start)
        return Gradient(stops: night.tints(softness: soft).map { tint in
            Gradient.Stop(color: tint.stage.color, location: share(tint.minute))
        })
    }
}

/// Keeps what was drawn last: a finger on the graph changes nothing about the night.
@MainActor
private final class LastDrawing {
    private var kept: NightDrawing?

    func drawing(of night: NightOfDay.Slept, _ kind: NightGraph.Size, in size: CGSize) -> NightDrawing {
        if let kept, kept.size == size, kept.kind == kind, kept.night == night { return kept }
        let new = NightDrawing(night, kind, size)
        kept = new
        return new
    }
}

/// The line and the air above it, in the colours of all stages or bright in one.
private struct NightLine: View, Equatable {
    var drawing: NightDrawing
    var stage: SleepStage?
    var tone: Color?

    var body: some View {
        Canvas { context, size in
            let line = drawing.line
            var air = line
            air.addLine(to: CGPoint(x: size.width, y: 0))
            air.addLine(to: .zero)
            air.closeSubpath()
            let fill: Color = tone ?? stage?.color ?? SleepStage.light.color
            context.fill(air, with: .linearGradient(
                Self.air(fill, stage == nil ? 0.16 : 0.5), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            let style = StrokeStyle(lineWidth: drawing.width, lineJoin: .round)
            let single: Color? = tone ?? stage?.color
            let colors: Gradient = single.map { Gradient(colors: [$0, $0]) } ?? drawing.colors
            context.stroke(line, with: .linearGradient(
                colors, startPoint: .zero, endPoint: CGPoint(x: size.width, y: 0)), style: style)
        }
    }

    /// Nothing at the top, fuller the deeper it reaches.
    private static func air(_ color: Color, _ most: Double) -> Gradient {
        Gradient(stops: [0, 0.3, 0.55, 0.8, 1].map { (depth: Double) in
            Gradient.Stop(color: color.opacity(most * pow(depth, 1.8)), location: depth)
        })
    }
}

/// The night comes out of nothing and goes back into it.
private struct SoftEnds: View {
    var share: Double

    var body: some View {
        LinearGradient(stops: [
            Gradient.Stop(color: .clear, location: 0), Gradient.Stop(color: .black, location: share),
            Gradient.Stop(color: .black, location: 1 - share), Gradient.Stop(color: .clear, location: 1),
        ], startPoint: .leading, endPoint: .trailing)
    }
}
