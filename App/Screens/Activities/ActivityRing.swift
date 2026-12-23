import MapKit
import ScreenData
import SwiftUI

/// The measures of an activity's ring; the same way round as the day's.
struct ActivityLayout: Equatable {
    var size: Double
    /// Where the bars begin and end, clockwise from the top.
    var from = 0.0, to = 2 * Double.pi
    var count = 96
    var depth = 20.0
    var width = 2.6

    static func hero(_ size: Double, hasRoute: Bool) -> Self { .init(size: size, depth: hasRoute ? 20 : 34, width: hasRoute ? 2.6 : 3.6) }
    static func page(_ size: Double) -> Self { .init(size: size, from: 0.98, to: 6.02, count: 144, depth: 40, width: 4) }

    var radius: Double { size / 2 }
    var inner: Double { radius - 6 - depth }
    /// How far the map stays inside the bars.
    var map: Double { inner * 2 - 12 }

    func angle(_ share: Double) -> Double { from + (to - from) * share }

    func share(_ place: CGPoint) -> Double {
        var angle = atan2(place.x - radius, radius - place.y)
        if angle < 0 { angle += 2 * .pi }
        return min(max((angle - from) / (to - from), 0), 1)
    }
}

/// An activity's bars: along its distance with the height, or along its time with the heart rate.
struct ActivityBars: View {
    var bars: [ActivityPage.Bar]
    var layout: ActivityLayout

    var body: some View {
        Canvas { context, size in
            context.translateBy(x: size.width / 2, y: size.height / 2)
            var paths = [Effort: Path]()
            for (i, bar) in bars.enumerated() {
                let angle = layout.angle((Double(i) + 0.5) / Double(bars.count))
                let length = 3 + Double(bar.height) * (layout.depth - 3)
                paths[bar.effort, default: Path()].addLines([
                    CGPoint(x: sin(angle) * layout.inner, y: -cos(angle) * layout.inner),
                    CGPoint(x: sin(angle) * (layout.inner + length), y: -cos(angle) * (layout.inner + length)),
                ])
            }
            for (effort, path) in paths {
                context.stroke(path, with: .color(effort.color), style: StrokeStyle(lineWidth: layout.width, lineCap: .round))
            }
        }
        .frame(width: layout.size, height: layout.size).accessibilityHidden(true)
    }
}

/// The route on a quiet map, in a circle. It leans in while a finger walks it.
struct RouteMap: View {
    var route: [CLLocationCoordinate2D]
    var dot: CLLocationCoordinate2D?
    var isHeld = false
    @State private var camera: MapCameraPosition

    init(route: [Place], dot: Place? = nil, isHeld: Bool = false) {
        self.route = route.map(\.coordinate)
        self.dot = dot?.coordinate
        self.isHeld = isHeld
        _camera = State(initialValue: .rect(Self.frame(self.route)))
    }

    var body: some View {
        Map(position: $camera, interactionModes: []) {
            MapPolyline(coordinates: route)
                .stroke(Color.routeEdge, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            MapPolyline(coordinates: route)
                .stroke(Color.route, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            if let dot {
                Annotation("", coordinate: dot) {
                    Circle().fill(Color.ink).frame(width: 11, height: 11).padding(4).background(Color.ground, in: .circle)
                        .overlay(Circle().stroke(Color.ink, lineWidth: 2))
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .allowsHitTesting(false)
        .clipShape(.circle)
        .accessibilityHidden(true)
    }

    /// The square around the route with air at its corners, where the circle cuts.
    private static func frame(_ route: [CLLocationCoordinate2D]) -> MKMapRect {
        let all = MKPolyline(coordinates: route, count: route.count).boundingMapRect
        let side = max(hypot(all.width, all.height) * 1.12, 800)
        return MKMapRect(x: all.midX - side / 2, y: all.midY - side / 2, width: side, height: side)
    }
}

private extension Place {
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}
