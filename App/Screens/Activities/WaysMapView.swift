import MapKit
import ScreenData
import SwiftUI

/// The lines of all ways, made once, away from the main thread.
final class WaysLines: @unchecked Sendable {  // not changed after it was made
    /// In the order of the page's ways: all of one, and its parts walked often before.
    let whole: [MKPolyline]
    let again: [[MKPolyline]]

    private init(_ page: WaysPage) {
        whole = page.ways.map { Self.line($0.line) }
        again = page.ways.map { $0.again.map(Self.line) }
    }

    @concurrent
    static func make(_ page: WaysPage) async -> WaysLines { WaysLines(page) }

    static func line(_ places: [Place]) -> MKPolyline {
        let places = places.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        return MKPolyline(coordinates: places, count: places.count)
    }
}

/// Apple's quiet map with everywhere somebody has been. Each year is one drawing, and while a finger holds a moment in
/// the past the year it lies in is one per month: then time moves by showing and hiding drawings, none is made again.
struct WaysMapView: UIViewRepresentable {
    var model: WaysModel
    var lines: WaysLines
    var shown: ClosedRange<Int>
    var touched: [String]
    var fit: WaysModel.Fit?
    /// What covers the map at its top and bottom.
    var covered: (top: CGFloat, bottom: CGFloat)
    var isSatellite: Bool

    func makeCoordinator() -> WaysMapKeeper { WaysMapKeeper(self) }

    func makeUIView(context: Context) -> TrailMapView {
        let map = TrailMapView()
        context.coordinator.furnish(map)
        return map
    }

    func updateUIView(_ map: TrailMapView, context: Context) {
        context.coordinator.show(self, on: map)
    }
}

/// Keeps the drawings on the map in step with the page.
@MainActor
final class WaysMapKeeper: NSObject {
    private enum Look { case walked, often, chosenEdge, chosen }

    private final class Lines: MKMultiPolyline {
        var look = Look.walked
        /// Counted from the first year; nil for a touched one.
        var year: Int?
        /// Nil for the drawing of a whole year.
        var month: Int?
    }

    private var view: WaysMapView
    /// The lines the drawings were made of.
    private var drawn: WaysLines?
    /// The indices of the ways of each year, oldest first.
    private var years: [[Int]] = []
    private var drawings: [[Lines]] = []
    /// The drawings by month of the year a moment in the past lies in.
    private var partial: (year: Int, drawings: [Lines])?
    private var chosen: [Lines] = []
    private var fit: UUID?
    /// For the pictures: the map is not drawn yet.
    private var isUnfinished = false

    init(_ view: WaysMapView) { self.view = view }

    func furnish(_ map: TrailMapView) {
        map.delegate = self
        map.preferredConfiguration = Self.style(isSatellite: view.isSatellite)
        map.insetsLayoutMarginsFromSafeArea = false
        map.showsCompass = false
        map.isPitchEnabled = false
        let compass = MKCompassButton(mapView: map)
        compass.compassVisibility = .adaptive
        compass.translatesAutoresizingMaskIntoConstraints = false
        map.addSubview(compass)
        NSLayoutConstraint.activate([
            compass.trailingAnchor.constraint(equalTo: map.trailingAnchor, constant: -16),
            compass.topAnchor.constraint(equalTo: map.safeAreaLayoutGuide.topAnchor, constant: 112),
        ])
        let touch = UITapGestureRecognizer(target: self, action: #selector(touch(_:)))
        let twice = UITapGestureRecognizer()
        twice.numberOfTapsRequired = 2
        twice.delegate = self
        touch.delegate = self
        touch.require(toFail: twice)  // two are the map's own: closer
        map.addGestureRecognizer(twice)
        map.addGestureRecognizer(touch)
        map.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (map: TrailMapView, _: UITraitCollection) in
            self?.drawAgain(on: map)
        }
        isUnfinished = true
        Show.unfinished += 1
    }

    // MARK: Following the page

    func show(_ view: WaysMapView, on map: TrailMapView) {
        let last = self.view
        self.view = view
        guard !map.bounds.isEmpty else {
            map.whenLaidOut = { [weak self, weak map] in
                guard let self, let map else { return }
                self.start(on: map)
            }
            return
        }
        if view.lines !== drawn { return start(on: map) }
        if view.covered != last.covered { cover(map) }
        if view.isSatellite != last.isSatellite {
            map.preferredConfiguration = Self.style(isSatellite: view.isSatellite)
            drawAgain(on: map)
        } else if view.shown != last.shown {
            showMonths(on: map)
        }
        if view.touched != last.touched { drawChosen(on: map) }
        follow(on: map)
    }

    private func start(on map: TrailMapView) {
        cover(map)
        drawn = view.lines
        let page = view.model.page
        years = Array(repeating: [], count: page.years)
        for (i, way) in page.ways.enumerated() { years[way.month / 12].append(i) }
        drawAgain(on: map)
        follow(on: map)
    }

    private func cover(_ map: TrailMapView) {
        map.layoutMargins = UIEdgeInsets(top: view.covered.top, left: 0, bottom: view.covered.bottom, right: 0)
    }

    private func follow(on map: TrailMapView) {
        guard let next = view.fit, next.id != fit else { return }
        let isFirst = fit == nil
        fit = next.id
        let box = next.box
        let corner = MKMapPoint(CLLocationCoordinate2D(latitude: box.north, longitude: box.west))
        let other = MKMapPoint(CLLocationCoordinate2D(latitude: box.south, longitude: box.east))
        var rect = MKMapRect(x: corner.x, y: corner.y, width: other.x - corner.x, height: other.y - corner.y)
        // One short way would be shown as close as a street.
        let least = 1500 * MKMapPointsPerMeterAtLatitude((box.south + box.north) / 2)
        if rect.width < least { rect = rect.insetBy(dx: (rect.width - least) / 2, dy: 0) }
        if rect.height < least { rect = rect.insetBy(dx: 0, dy: (rect.height - least) / 2) }
        map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 24, left: 28, bottom: 24, right: 28),
                              animated: !isFirst && !UIAccessibility.isReduceMotionEnabled)
    }

    // MARK: Drawing

    private func drawAgain(on map: TrailMapView) {
        map.removeOverlays(map.overlays)
        partial = nil
        chosen = []
        drawings = years.enumerated().map { year, ways in make(ways, year: year, month: nil) }
        map.addOverlays(drawings.flatMap(\.self), level: .aboveRoads)
        showMonths(on: map)
        drawChosen(on: map)
    }

    private func make(_ ways: [Int], year: Int, month: Int?) -> [Lines] {
        var made: [Lines] = []
        let whole = ways.map { view.lines.whole[$0] }, again = ways.flatMap { view.lines.again[$0] }
        for (polylines, look) in [(whole, Look.walked), (again, .often)] where !polylines.isEmpty {
            let lines = Lines(polylines)
            (lines.look, lines.year, lines.month) = (look, year, month)
            made.append(lines)
        }
        return made
    }

    /// Whether all of a year's ways are shown, none, or only some: then it is drawn month by month.
    private func coverage(_ year: Int) -> (isWhole: Bool, isNone: Bool) {
        let ways = years[year], months = view.model.page.ways
        guard let first = ways.first, let last = ways.last else { return (false, true) }
        let shown = view.shown
        return (shown.contains(months[first].month) && shown.contains(months[last].month),
                months[last].month < shown.lowerBound || months[first].month > shown.upperBound)
    }

    private func showMonths(on map: TrailMapView) {
        let split = years.indices.first { year in
            let part = coverage(year)
            return !part.isWhole && !part.isNone
        }
        if split != partial?.year {
            if let partial { map.removeOverlays(partial.drawings) }
            partial = nil
            if let split {
                let page = view.model.page
                var months: [Lines] = []
                var start = 0
                let ways = years[split]
                // The ways are oldest first: each month is a run of them.
                for end in 1...ways.count where end == ways.count || page.ways[ways[end]].month != page.ways[ways[start]].month {
                    months += make(Array(ways[start..<end]), year: split, month: page.ways[ways[start]].month)
                    start = end
                }
                map.addOverlays(months, level: .aboveRoads)
                partial = (split, months)
                // The drawing of the whole year leaves a moment later: the new ones are not on the screen yet.
                Task { [weak self, weak map] in
                    try? await Task.sleep(for: .milliseconds(80))
                    if let self, let map { self.shade(on: map) }
                }
                shade(on: map, keeping: split)
                return
            }
        }
        shade(on: map)
    }

    /// How strongly each drawing stands. Nothing is drawn again for this.
    private func shade(on map: TrailMapView, keeping year: Int? = nil) {
        for lines in drawings.joined() where lines.year != year {
            map.renderer(for: lines)?.alpha = alpha(lines)
        }
        for lines in partial?.drawings ?? [] { map.renderer(for: lines)?.alpha = alpha(lines) }
    }

    private func alpha(_ lines: Lines) -> CGFloat {
        guard let year = lines.year else { return 1 }
        // The others step back while some are looked at.
        let strength: CGFloat = view.touched.isEmpty ? 1 : 0.4
        if let month = lines.month { return view.shown.contains(month) ? strength : 0 }
        return year != partial?.year && coverage(year).isWhole ? strength : 0
    }

    private func drawChosen(on map: TrailMapView) {
        map.removeOverlays(chosen)
        chosen = []
        let ids = Set(view.touched)
        if !ids.isEmpty {
            let lines = view.model.page.ways.indices.filter { ids.contains(view.model.page.ways[$0].id) }
                .map { view.lines.whole[$0] }
            chosen = [Look.chosenEdge, .chosen].map { look in
                let drawing = Lines(lines)
                drawing.look = look
                return drawing
            }
            map.addOverlays(chosen, level: .aboveRoads)
        }
        shade(on: map)
    }

    private static func style(isSatellite: Bool) -> MKMapConfiguration {
        guard !isSatellite else {
            // Flat: laid over hills the lines come out several times as wide.
            let style = MKHybridMapConfiguration(elevationStyle: .flat)
            style.pointOfInterestFilter = .excludingAll
            return style
        }
        let style = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        style.pointOfInterestFilter = MKPointOfInterestFilter(including: [.nationalPark, .park])
        return style
    }

    // MARK: Touches

    @objc private func touch(_ touch: UITapGestureRecognizer) {
        guard let map = touch.view as? TrailMapView else { return }
        let place = touch.location(in: map)
        let here = map.convert(place, toCoordinateFrom: map)
        let beside = map.convert(CGPoint(x: place.x + 22, y: place.y), toCoordinateFrom: map)
        let reach = MKMapPoint(here).distance(to: MKMapPoint(beside))
        view.model.touch(Place(latitude: here.latitude, longitude: here.longitude), within: reach)
    }
}

extension WaysMapKeeper: MKMapViewDelegate {
    func mapView(_ map: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
        guard let lines = overlay as? Lines else { return MKOverlayRenderer(overlay: overlay) }
        let renderer = MKMultiPolylineRenderer(multiPolyline: lines)
        // Over pictures from above the light colour of the dark look shows.
        let traits = view.isSatellite
            ? map.traitCollection.modifyingTraits { $0.userInterfaceStyle = .dark } : map.traitCollection
        let (color, width): (Color, CGFloat) = switch lines.look {
        // Faint enough that the years, and what was walked often, add up.
        case .walked: (.accent.opacity(view.isSatellite ? 0.7 : 0.5), 2.5)
        case .often: (.accent.opacity(view.isSatellite ? 0.85 : 0.65), 3.5)
        case .chosenEdge: (.routeEdge, 9)
        case .chosen: (.route, 4.5)
        }
        // The drawing happens elsewhere, where nobody knows whether it is dark.
        renderer.strokeColor = UIColor(color).resolvedColor(with: traits)
        renderer.lineWidth = width
        renderer.lineCap = .round
        renderer.lineJoin = .round
        renderer.alpha = alpha(lines)
        return renderer
    }

    func mapViewDidFinishRenderingMap(_ map: MKMapView, fullyRendered: Bool) {
        guard isUnfinished, fullyRendered else { return }
        isUnfinished = false
        Show.unfinished -= 1
    }
}

extension WaysMapKeeper: UIGestureRecognizerDelegate {
    func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }
}
