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

/// The route on a quiet map, in a circle. The map is one finished picture, only moved and enlarged around the dot
/// while a finger walks the route.
struct RouteMap: View {
    var id: String
    var dot: Place?
    var size: Double
    var isNear: Bool
    private let square: MKMapRect
    private let line: Path
    @State private var picture: UIImage?
    @Environment(\.colorScheme) private var colorScheme

    /// `ready`: the map's picture where it must be there at once, as on a picture to share.
    init(id: String, route: [Place], dot: Place?, size: Double, isNear: Bool = false, ready: UIImage? = nil) {
        (self.id, self.dot, self.size, self.isNear) = (id, dot, size, isNear)
        _picture = State(initialValue: ready)
        let points = route.map(\.point)
        square = Self.square(around: points)
        var line = Path()
        line.addLines(points.map { [square] in Self.place($0, in: square, size) })
        self.line = line
    }

    var body: some View {
        let at = dot.map { Self.place($0.point, in: square, size) }
        let scale: CGFloat = isNear && at != nil ? 2.4 : 1, size = CGFloat(size)
        // The dot in the middle, but never past the edge of the picture.
        let shift = { (value: CGFloat) -> CGFloat in min(max(size / 2 - value * scale, size - size * scale), 0) }
        let move = CGSize(width: shift(at?.x ?? 0), height: shift(at?.y ?? 0))
        ZStack(alignment: .topLeading) {
            Color.raised
            map.frame(width: size, height: size).scaleEffect(scale, anchor: .topLeading).offset(move)
            if let at {
                Circle().fill(Color.ink).frame(width: 11, height: 11).padding(4).background(Color.ground, in: .circle)
                    .overlay(Circle().stroke(Color.ink, lineWidth: 2))
                    .offset(x: at.x * scale + move.width - 9.5, y: at.y * scale + move.height - 9.5)
            }
        }
        .frame(width: size, height: size).clipShape(.circle)
        .accessibilityHidden(true)
        .task(id: colorScheme) {
            let isThere = picture != nil
            Show.unfinished += 1
            defer { Show.unfinished -= 1 }
            guard let made = await Self.picture(of: square, id: id, colorScheme: colorScheme), !Task.isCancelled else { return }
            withAnimation(isThere ? nil : .easeOut(duration: 0.25)) { picture = made }
        }
    }

    /// The map under a way's line, kept for the next time.
    static func ready(id: String, route: [Place], colorScheme: ColorScheme) async -> UIImage? {
        await picture(of: square(around: route.map(\.point)), id: id, colorScheme: colorScheme)
    }

    private static func picture(of square: MKMapRect, id: String, colorScheme: ColorScheme) async -> UIImage? {
        let key = "\(id) \(colorScheme)" as NSString
        if let known = pictures.object(forKey: key) { return known }
        let looks = UITraitCollection {
            $0.userInterfaceStyle = colorScheme == .dark ? .dark : .light
            $0.displayScale = 3
        }
        let made = await snapshot(of: square, looks: looks)
        if let made { pictures.setObject(made, forKey: key) }
        return made
    }

    private var map: some View {
        ZStack {
            if let picture {
                Image(uiImage: picture).resizable()
                    .saturation(0).contrast(colorScheme == .dark ? 0.8 : 0.5).brightness(colorScheme == .dark ? -0.12 : 0.32)
                    .overlay { Rectangle().fill(Color.quiet).opacity(colorScheme == .dark ? 0.8 : 0.25).blendMode(.color) }
                    .transition(.opacity)
            }
            line.stroke(Color.routeEdge, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            line.stroke(Color.route, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        .compositingGroup()
    }

    private static let pictures: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 12
        return cache
    }()

    nonisolated private static func snapshot(of square: MKMapRect, looks: UITraitCollection) async -> UIImage? {
        let options = MKMapSnapshotter.Options()
        options.mapRect = square
        options.size = CGSize(width: 480, height: 480)
        options.traitCollection = looks
        // The picture from above without its colours: relief, and no names or road signs.
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .realistic)
        let maker = MKMapSnapshotter(options: options)
        return await withCheckedContinuation { done in
            maker.start(with: .global(qos: .userInitiated)) { snapshot, _ in done.resume(returning: snapshot?.image) }
        }
    }

    /// The square around the route with air at its corners, where the circle cuts.
    private static func square(around points: [MKMapPoint]) -> MKMapRect {
        let all = points.reduce(MKMapRect.null) { $0.union(MKMapRect(origin: $1, size: MKMapSize())) }
        let side = max(hypot(all.width, all.height) * 1.12, 800)
        return MKMapRect(x: all.midX - side / 2, y: all.midY - side / 2, width: side, height: side)
    }

    private static func place(_ point: MKMapPoint, in square: MKMapRect, _ size: Double) -> CGPoint {
        CGPoint(x: (point.x - square.minX) / square.width * size, y: (point.y - square.minY) / square.height * size)
    }
}

private extension Place {
    var point: MKMapPoint { MKMapPoint(CLLocationCoordinate2D(latitude: latitude, longitude: longitude)) }
}
