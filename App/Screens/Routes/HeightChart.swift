import AppCore
import ScreenData
import SwiftUI
import Trails

/// Distance, climb and time of a way, or what lies behind a finger on it. The places stay the same.
struct WayFigures: View {
    /// What is known before the line is there.
    var metres: Double
    /// It goes on beyond what is known of it.
    var isOpenEnded = false
    var profile: TrailProfile?
    /// It may still get heights.
    var isWaiting = false
    var shape: RouteShape?
    var held: Double?
    var words: Words

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            NamedFigure(value: distance, name: "Distance")
            if let profile {
                if let held, let height: Double = shape?.height(at: held) {
                    NamedFigure(value: words.height(height), name: "Elevation")
                } else {
                    NamedFigure(value: words.height(profile.up), name: "Climb")
                }
                NamedFigure(value: words.length(seconds(of: profile) / 60), name: "Time")
            } else if isWaiting {
                NamedFigure(value: " ", name: "Climb")
                NamedFigure(value: " ", name: "Time")
            }
        }
        .monospacedDigit().titleSize()
    }

    private var distance: String {
        let text: String = words.distance(held ?? metres)
        return isOpenEnded && held == nil ? text.replacing(" ", with: "+ ", maxReplacements: 1) : text
    }

    private func seconds(of profile: TrailProfile) -> Double {
        held.flatMap { shape?.seconds(to: $0) } ?? profile.seconds
    }
}

/// Height over distance, coloured by how steep it is. A finger walks along it: the page then shows what lies behind it.
struct HeightChart: View {
    var shape: RouteShape
    var words: Words
    /// Metres from the start to the finger.
    @Binding var held: Double?

    @State private var clicks = Clicks.night
    @State private var touches = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            caption.font(.system(size: 14)).foregroundStyle(Color.ink2).monospacedDigit().fixedPlaceSize()
            chart.frame(height: 96)
        }
        .task(id: touches) {
            guard touches > 0, (try? await Task.sleep(for: .seconds(1.8))) != nil else { return }
            held = nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Height profile").accessibilityValue(spoken)
        .accessibilityAdjustableAction { direction in
            let step: Double = shape.metres / 50 * (direction == .increment ? 1 : -1)
            held = min(max((held ?? 0) + step, 0), shape.metres)
            touches += 1
        }
    }

    /// From the lowest to the highest place, or how steep it is under the finger.
    private var caption: some View {
        HStack(spacing: 4) {
            if let held, let slope: Double = shape.slope(at: held) {
                Image(systemName: slope < 0 ? "arrow.down.right" : "arrow.up.right").imageScale(.small)
                Text("\(Int((abs(slope) * 100).rounded()))%")
            } else {
                Text(range)
            }
        }
        .frame(height: 18)
    }

    private var range: String {
        guard let profile: TrailProfile = shape.profile else { return "" }
        let unit: Double = words.isImperial ? 0.3048 : 1
        return "\(words.number(profile.lowest / unit)) to \(words.height(profile.highest))"
    }

    private var spoken: String {
        guard let held, let height: Double = shape.height(at: held) else { return range }
        return "\(words.distance(held)), \(words.height(height))"
    }

    private var chart: some View {
        GeometryReader { space in
            let width: CGFloat = max(space.size.width, 1)
            ZStack(alignment: .topLeading) {
                Hills(heights: shape.hills, slopes: shape.slopes).equatable()
                if let held {
                    let place: CGPoint = Hills.place(of: held, in: shape, space.size)
                    Capsule().fill(Color.ink).frame(width: 3.5, height: 23)
                        .background { Capsule().fill(Color.ground).padding(-2) }
                        .offset(x: place.x - 1.75, y: min(max(place.y - 11.5, 0), space.size.height - 23))
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.18), value: held == nil)
            .contentShape(.rect)
            .gesture(Scrub(move: { hold(metres($0.x, width)) }, end: { held = nil }))
            .onTapGesture { place in
                held = metres(place.x, width)
                touches += 1
            }
        }
    }

    private func metres(_ x: CGFloat, _ width: CGFloat) -> Double { min(max(Double(x / width), 0), 1) * shape.metres }

    /// A click for every bit of the way, a harder one at every whole mile or kilometre.
    private func hold(_ metres: Double) {
        defer { held = metres }
        guard let held else {
            clicks = .night
            return Clicker.shared.wake()
        }
        // As far apart under the finger as those of a night of eight hours.
        let scale: Double = 480 / max(shape.metres, 1), unit: Double = words.isImperial ? 1609.344 : 1000
        let step: Click? = clicks.move(from: held * scale, to: metres * scale, within: 0...480,
                                       at: ProcessInfo.processInfo.systemUptime)
        if step == .end {
            Clicker.shared.play(.end)
        } else if Int(held / unit) != Int(metres / unit) {
            Clicker.shared.play(.mark)
        } else if let step {
            Clicker.shared.play(step)
        }
    }
}

/// The hills themselves. A finger on them changes nothing about them.
private struct Hills: View, Equatable {
    var heights: [TrailProfile.Height]
    var slopes: [Double]

    /// A flat way stays flat: at least so many metres fill the height.
    private static let least = 50.0

    var body: some View {
        Canvas { context, size in
            guard let first: TrailProfile.Height = heights.first, let last: TrailProfile.Height = heights.last else { return }
            let (low, span) = Self.measure(heights)
            let length: Double = max(last.at - first.at, 1)
            var line = Path()
            line.addLines(heights.map { height in
                CGPoint(x: (height.at - first.at) / length * size.width, y: Self.y(height.metres, low, span, size.height))
            })
            var ground: Path = line
            ground.addLine(to: CGPoint(x: size.width, y: size.height))
            ground.addLine(to: CGPoint(x: 0, y: size.height))
            ground.closeSubpath()
            let end = CGPoint(x: size.width, y: 0)
            context.fill(ground, with: .linearGradient(Self.gradient(slopes, 0.2), startPoint: .zero, endPoint: end))
            context.stroke(line, with: .linearGradient(Self.gradient(slopes, 1), startPoint: .zero, endPoint: end),
                           style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
    }

    static func place(of metres: Double, in shape: RouteShape, _ size: CGSize) -> CGPoint {
        let (low, span) = measure(shape.hills)
        return CGPoint(x: metres / max(shape.metres, 1) * size.width,
                       y: y(shape.height(at: metres) ?? low, low, span, size.height))
    }

    private static func measure(_ heights: [TrailProfile.Height]) -> (low: Double, span: Double) {
        let low: Double = heights.lazy.map(\.metres).min() ?? 0, high: Double = heights.lazy.map(\.metres).max() ?? 0
        return (low, max(high - low, least))
    }

    /// With room for the line at the top, and a strip of ground below the lowest place.
    private static func y(_ metres: Double, _ low: Double, _ span: Double, _ height: CGFloat) -> CGFloat {
        2 + (1 - (metres - low) / span) * (height - 14)
    }

    private static func gradient(_ slopes: [Double], _ opacity: Double) -> Gradient {
        guard slopes.count > 1 else {
            let color: Color = Effort(slope: slopes.first ?? 0).color.opacity(opacity)
            return Gradient(colors: [color, color])
        }
        return Gradient(stops: slopes.enumerated().map { part, slope in
            Gradient.Stop(color: Effort(slope: slope).color.opacity(opacity),
                          location: (Double(part) + 0.5) / Double(slopes.count))
        })
    }
}

extension Effort {
    /// What a slope feels like on foot, up or down: over 6, 12 and 20 %.
    init(slope: Double) {
        self = switch slope {
        case ..<0.06: .easy
        case ..<0.12: .steady
        case ..<0.2: .hard
        default: .veryHard
        }
    }
}

extension TrailGrade {
    /// The same four steps in the same colours as everywhere.
    var effort: Effort {
        switch self {
        case .easy: .easy
        case .moderate: .steady
        case .hard: .hard
        case .veryHard: .veryHard
        }
    }

    var title: String {
        switch self {
        case .easy: "Easy"
        case .moderate: "Moderate"
        case .hard: "Hard"
        case .veryHard: "Very hard"
        }
    }
}
