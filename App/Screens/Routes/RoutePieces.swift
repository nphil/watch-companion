import AppCore
import ScreenData
import SwiftUI
import WatchLink

/// A route's line alone, north up: the small picture in the list.
struct LinePicture: View {
    var line: [Route.Point]

    var body: some View {
        Canvas { context, size in
            context.stroke(Self.path(line, in: size), with: .color(.route),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 52, height: 52)
        .background(Color.raised, in: .rect(cornerRadius: 15, style: .continuous))
        .accessibilityHidden(true)
    }

    private static func path(_ line: [Route.Point], in size: CGSize) -> Path {
        guard let first: Route.Point = line.first else { return Path() }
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

/// What a route's page shows of the whole line.
struct RouteShape: Sendable {
    /// For the map.
    var places: [Place]
    /// Metres along the route and above the sea.
    var heights: [CGPoint]

    @concurrent
    static func of(_ route: Route) async -> RouteShape {
        let places: [Place] = RouteShelf.sample(route.points, most: 700).map {
            Place(latitude: $0.latitude, longitude: $0.longitude)
        }
        let along: [Double] = route.distances()
        var heights: [CGPoint] = []
        for (i, point) in route.points.enumerated() {
            if let height: Double = point.height { heights.append(CGPoint(x: along[i], y: height)) }
        }
        return RouteShape(places: places, heights: RouteShelf.sample(heights, most: 300))
    }
}

/// Height over distance, with the lowest and highest height written at it.
struct HeightProfile: View {
    var heights: [CGPoint]
    var words: Words

    private var low: Double { Double(heights.map(\.y).min() ?? 0) }
    private var high: Double { Double(heights.map(\.y).max() ?? 0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(words.height(high))
            chart.frame(height: 90)
            Text(words.height(low))
        }
        .font(.system(size: 13)).foregroundStyle(Color.ink2).monospacedDigit()
        .padding(16).panel()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Height profile")
        .accessibilityValue("From \(words.height(low)) to \(words.height(high))")
    }

    private var chart: some View {
        Canvas { context, size in
            let line: Path = path(in: size)
            var area: Path = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .color(.energyFill))
            context.stroke(line, with: .color(.energy), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        }
    }

    private func path(in size: CGSize) -> Path {
        let start: Double = Double(heights.first?.x ?? 0)
        let length: Double = max(Double(heights.last?.x ?? 0) - start, 1)
        // A flat route stays flat: at least 50 metres fill the chart's height.
        let span: Double = max(high - low, 50), floor: Double = low
        let places: [CGPoint] = heights.map { point in
            let x: Double = (Double(point.x) - start) / length * Double(size.width)
            let y: Double = Double(size.height) - 1 - (Double(point.y) - floor) / span * (Double(size.height) - 2)
            return CGPoint(x: x, y: y)
        }
        var path = Path()
        path.addLines(places)
        return path
    }
}
