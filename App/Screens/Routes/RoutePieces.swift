import Outland
import SwiftUI
import WatchLink

/// A route's line alone, north up: the small picture in the list.
struct LinePicture: View {
    /// Degrees north and east.
    private let line: [(latitude: Double, longitude: Double)]

    init(line: [Route.Point]) { self.line = line.map { ($0.latitude, $0.longitude) } }
    init(places: [MapPlace]) { line = places.map { ($0.latitude, $0.longitude) } }

    var body: some View {
        Canvas { context, size in
            context.stroke(Self.path(line, in: size), with: .color(.route),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 52, height: 52)
        .background(Color.raised, in: .rect(cornerRadius: 15, style: .continuous))
        .accessibilityHidden(true)
    }

    private static func path(_ line: [(latitude: Double, longitude: Double)], in size: CGSize) -> Path {
        guard let first = line.first else { return Path() }
        // Flat is good enough this small: east is narrower than north by the cosine of the latitude.
        let narrowing: Double = cos(first.latitude * .pi / 180)
        let across: [Double] = line.map { $0.longitude * narrowing }
        let up: [Double] = line.map(\.latitude)
        let left: Double = across.min() ?? 0, right: Double = across.max() ?? 0
        let bottom: Double = up.min() ?? 0, top: Double = up.max() ?? 0
        let span: Double = max(right - left, top - bottom, 1e-6)
        let scale: Double = (Double(size.width) - 14) / span
        let middle: Double = (left + right) / 2, height: Double = (bottom + top) / 2
        let places: [CGPoint] = line.indices.map { i in
            let x: Double = Double(size.width) / 2 + (across[i] - middle) * scale
            let y: Double = Double(size.height) / 2 - (up[i] - height) * scale
            return CGPoint(x: x, y: y)
        }
        var path = Path()
        path.addLines(places)
        return path
    }
}
