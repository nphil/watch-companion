import MapKit
import Outland
import SwiftUI
import Trails

/// Apple's map with the trails on it. All trails are one drawing, however many there are, so that it moves smoothly.
struct TrailMap: UIViewRepresentable {
    var trails: [Trail]
    /// The ids of those walked: calmer lines.
    var walked: Set<String>
    /// The one looked at, as its page has it: its whole line once that is there.
    var chosen: Trail?
    var line: [MapPlace]?
    /// The finger on its heights, or on those of what is drawn.
    var spot: MapPlace?
    /// While somebody draws a route a touch is a place of it.
    var drawn: Drawn?
    var goal: TrailsModel.Goal?
    /// What covers the map at its top and bottom.
    var covered: (top: CGFloat, bottom: CGFloat)
    var isSatellite: Bool
    var showsPerson: Bool
    /// The land in sight, whenever the map comes to rest.
    var moved: (TrailRegion) -> Void
    var touched: (Trail) -> Void
    /// A touch for the drawing, and the metres that a finger is wide there.
    var placed: (MapPlace, Double) -> Void
    /// The touch before was the first half of a double tap, which is the map's own.
    var takenBack: () -> Void

    struct Drawn: Equatable {
        var line: [MapPlace]
        /// The parts of it that follow nothing.
        var straight: [[MapPlace]]
        /// Those touched, in order; a last one that is the first again is left out.
        var places: [MapPlace]
        /// Touched since, with no way there yet.
        var ahead: [MapPlace]
        /// Another one shows all of it.
        var view: UUID?
    }

    func makeCoordinator() -> TrailMapKeeper { TrailMapKeeper(self) }

    func makeUIView(context: Context) -> TrailMapView {
        let map = TrailMapView()
        context.coordinator.furnish(map)
        return map
    }

    func updateUIView(_ map: TrailMapView, context: Context) {
        context.coordinator.show(self, on: map)
    }
}

/// Tells once when it has its size: only then land can be fitted into it.
final class TrailMapView: MKMapView {
    var whenLaidOut: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty, let whenLaidOut else { return }
        self.whenLaidOut = nil
        whenLaidOut()
    }
}

/// Keeps what is drawn on the map in step with the page.
@MainActor
final class TrailMapKeeper: NSObject {
    private enum Look { case edge, path, track, walkedPath, walkedTrack, chosenEdge, chosen, straight, ahead }

    /// Many lines with one look.
    private final class Lines: MKMultiPolyline {
        var look = Look.path
    }

    /// Where a trail begins, the finger on its heights, or a place that was touched.
    private final class Spot: NSObject, MKAnnotation {
        enum Kind { case main, place }

        @objc dynamic var coordinate: CLLocationCoordinate2D
        let kind: Kind

        init(_ coordinate: CLLocationCoordinate2D, _ kind: Kind = .main) { (self.coordinate, self.kind) = (coordinate, kind) }
    }

    private var page: TrailMap
    private var all: [Lines] = []
    private var one: [Lines] = []
    private var dot: Spot?
    private var way: [Lines] = []
    /// The places of the drawing, in order.
    private var pins: [Spot] = []
    private let placing = UITapGestureRecognizer()
    private weak var touching: UITapGestureRecognizer?
    /// When and where the drawing was touched last.
    private var placed: (time: TimeInterval, at: CGPoint)?
    private var goal: UUID?
    /// Where the map was before a trail was looked at.
    private var before: MKMapCamera?
    /// For the pictures: the map is not drawn yet.
    private var isUnfinished = false

    init(_ page: TrailMap) { self.page = page }

    func furnish(_ map: TrailMapView) {
        map.delegate = self
        map.preferredConfiguration = Self.style(isSatellite: page.isSatellite)
        map.tintColor = .systemBlue
        // The margins are what covers it, and say so by themselves.
        map.insetsLayoutMarginsFromSafeArea = false
        // Ours sits below the round buttons.
        map.showsCompass = false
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
        // A drawing answers at once, without waiting for a second tap.
        placing.addTarget(self, action: #selector(place(_:)))
        placing.delegate = self
        self.touching = touch
        for tap in [twice, touch, placing] { map.addGestureRecognizer(tap) }
        map.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (map: TrailMapView, _: UITraitCollection) in
            self?.drawAgain(on: map)
        }
        isUnfinished = true
        Show.unfinished += 1
    }

    // MARK: Following the page

    func show(_ page: TrailMap, on map: TrailMapView) {
        let last = self.page
        self.page = page
        guard !map.bounds.isEmpty else {
            map.whenLaidOut = { [weak self, weak map] in
                guard let self, let map else { return }
                self.start(on: map)
            }
            return
        }
        if page.isSatellite != last.isSatellite {
            map.preferredConfiguration = Self.style(isSatellite: page.isSatellite)
            drawAgain(on: map)
        }
        if page.covered != last.covered { cover(map) }
        if page.showsPerson != map.showsUserLocation { map.showsUserLocation = page.showsPerson }
        if page.trails != last.trails || page.walked != last.walked { drawAll(on: map) }
        if page.chosen != last.chosen || page.line != last.line { drawOne(on: map, isNew: page.chosen != last.chosen) }
        if page.drawn != last.drawn { drawWay(on: map, last: last.drawn) }
        if page.spot != last.spot || page.line != last.line { moveDot(on: map) }
        follow(on: map)
    }

    private func start(on map: TrailMapView) {
        cover(map)
        map.showsUserLocation = page.showsPerson
        drawAll(on: map)
        drawOne(on: map, isNew: true)
        drawWay(on: map, last: nil)
        moveDot(on: map)
        follow(on: map)
    }

    private func follow(on map: TrailMapView) {
        guard let next = page.goal, next.id != goal else { return }
        let isFirst = goal == nil
        goal = next.id
        before = nil
        // As wide as the land, and as much of its length as there is room for: then all that is in sight was searched.
        let land = next.land.rect, free = map.bounds.inset(by: map.layoutMargins)
        let length = min(land.height, land.width * free.height / max(free.width, 1))
        let part = MKMapRect(x: land.minX, y: land.midY - length / 2, width: land.width, height: length)
        show(part, on: map, air: .zero, isAnimated: !isFirst)
    }

    private func cover(_ map: TrailMapView) {
        map.layoutMargins = UIEdgeInsets(top: page.covered.top, left: 0, bottom: page.covered.bottom, right: 0)
    }

    private func show(_ rect: MKMapRect, on map: TrailMapView, air: UIEdgeInsets, isAnimated: Bool) {
        map.setVisibleMapRect(rect, edgePadding: air, animated: isAnimated && !UIAccessibility.isReduceMotionEnabled)
    }

    // MARK: Drawing

    private func drawAgain(on map: TrailMapView) {
        drawAll(on: map)
        drawOne(on: map, isNew: false)
        drawWay(on: map, last: page.drawn)
        let spots = [dot].compactMap(\.self) + pins
        map.removeAnnotations(spots)
        map.addAnnotations(spots)
    }

    private func drawAll(on map: TrailMapView) {
        map.removeOverlays(all)
        var paths: [MKPolyline] = [], tracks: [MKPolyline] = [], walkedPaths: [MKPolyline] = [], walkedTracks: [MKPolyline] = []
        for trail in page.trails {
            let line = Self.line(trail.wholeLine)
            switch (trail.kind == .track, page.walked.contains(trail.id)) {
            case (false, false): paths.append(line)
            case (true, false): tracks.append(line)
            case (false, true): walkedPaths.append(line)
            case (true, true): walkedTracks.append(line)
            }
        }
        all = [lines(paths + walkedPaths, .edge), lines(walkedTracks, .walkedTrack), lines(walkedPaths, .walkedPath),
               lines(tracks, .track), lines(paths, .path)].compactMap(\.self)
        // Below the one looked at.
        for (i, lines) in all.enumerated() { map.insertOverlay(lines, at: i, level: .aboveRoads) }
    }

    private func drawOne(on map: TrailMapView, isNew: Bool) {
        map.removeOverlays(one)
        one = []
        dim(on: map)
        guard let trail = page.chosen else {
            dot.map(map.removeAnnotation)
            dot = nil
            if let before { map.setCamera(before, animated: !UIAccessibility.isReduceMotionEnabled) }
            return before = nil
        }
        let line = Self.line(page.line ?? trail.wholeLine)
        one = [lines([line], .chosenEdge), lines([line], .chosen)].compactMap(\.self)
        map.addOverlays(one, level: .aboveRoads)
        guard isNew else { return }
        if before == nil { before = map.camera.copy() as? MKMapCamera }
        dot.map(map.removeAnnotation)
        let dot = Spot(trail.start.coordinate)
        map.addAnnotation(dot)
        self.dot = dot
        // At the top as much as the buttons at the right reach down.
        show(trail.box.rect, on: map, air: UIEdgeInsets(top: 50, left: 36, bottom: 32, right: 36), isAnimated: true)
    }

    /// The others step back while one is looked at.
    private func dim(on map: TrailMapView) {
        for lines in all { map.renderer(for: lines)?.alpha = page.chosen == nil ? 1 : 0.4 }
    }

    /// Of a drawing only the finger has one: its places have their own.
    private func moveDot(on map: TrailMapView) {
        guard let place = page.spot ?? page.chosen.map({ page.line?.first ?? $0.start }) else {
            dot.map(map.removeAnnotation)
            return dot = nil
        }
        if let dot { return dot.coordinate = place.coordinate }
        let dot = Spot(place.coordinate)
        map.addAnnotation(dot)
        self.dot = dot
    }

    // MARK: The drawing

    private func drawWay(on map: TrailMapView, last: TrailMap.Drawn?) {
        let old = way, drawn = page.drawn
        placing.isEnabled = drawn != nil
        touching?.isEnabled = drawn == nil
        way = []
        if let drawn, drawn.line.count > 1 {
            let line = Self.line(drawn.line)
            way = [lines([line], .chosenEdge), lines([line], .chosen), lines(drawn.straight.map(Self.line), .straight)]
                .compactMap(\.self)
        }
        if let drawn, let end = drawn.line.last, !drawn.ahead.isEmpty {
            way += [lines([Self.line([end] + drawn.ahead)], .ahead)].compactMap(\.self)
        }
        map.addOverlays(way, level: .aboveRoads)
        // The old line leaves when the new one is drawn: without any for a moment it would blink.
        if drawn == nil {
            map.removeOverlays(old)
        } else {
            Task { [weak map] in
                try? await Task.sleep(for: .milliseconds(150))
                map?.removeOverlays(old)
            }
        }
        pin((drawn?.places ?? []) + (drawn?.ahead ?? []), on: map)
        if let drawn, drawn.line.count > 1, drawn.view != nil, drawn.view != last?.view {
            show(Self.line(drawn.line).boundingMapRect, on: map, air: UIEdgeInsets(top: 50, left: 36, bottom: 32, right: 36),
                 isAnimated: true)
        }
    }

    /// A place that was touched goes to the trail it meant, instead of another one appearing there.
    private func pin(_ places: [MapPlace], on map: TrailMapView) {
        if pins.count > places.count {
            map.removeAnnotations(Array(pins[places.count...]))
            pins.removeLast(pins.count - places.count)
        }
        let isStill = UIAccessibility.isReduceMotionEnabled
        for (pin, place) in zip(pins, places) where pin.coordinate.latitude != place.latitude || pin.coordinate.longitude != place.longitude {
            UIView.animate(withDuration: isStill ? 0 : 0.25) { pin.coordinate = place.coordinate }
        }
        let new = places.indices.dropFirst(pins.count).map { Spot(places[$0].coordinate, $0 == 0 ? .main : .place) }
        map.addAnnotations(new)
        pins += new
    }

    private func lines(_ lines: [MKPolyline], _ look: Look) -> Lines? {
        guard !lines.isEmpty else { return nil }
        let made = Lines(lines)
        made.look = look
        return made
    }

    private static func line(_ places: [MapPlace]) -> MKPolyline {
        MKPolyline(coordinates: places.map(\.coordinate), count: places.count)
    }

    private static func style(isSatellite: Bool) -> MKMapConfiguration {
        guard !isSatellite else {
            // Flat: laid over hills the lines come out several times as wide.
            let style = MKHybridMapConfiguration(elevationStyle: .flat)
            style.pointOfInterestFilter = places
            return style
        }
        let style = MKStandardMapConfiguration(elevationStyle: .realistic, emphasisStyle: .muted)
        style.pointOfInterestFilter = places
        return style
    }

    /// What matters to someone on foot.
    private static let places = MKPointOfInterestFilter(including: [.parking, .hiking, .campground, .nationalPark, .park])

    // MARK: Touches

    @objc private func touch(_ touch: UITapGestureRecognizer) {
        guard let map = touch.view as? TrailMapView else { return }
        let (spot, reach) = spot(touch.location(in: map), on: map)
        let near = page.trails.map { (trail: $0, off: $0.distance(from: spot)) }.min { $0.off < $1.off }
        if let near, near.off <= reach { page.touched(near.trail) }
    }

    @objc private func place(_ touch: UITapGestureRecognizer) {
        guard let map = touch.view as? TrailMapView else { return }
        let at = touch.location(in: map), now = ProcessInfo.processInfo.systemUptime
        if let placed, now - placed.time < 0.35, hypot(at.x - placed.at.x, at.y - placed.at.y) < 40 {
            self.placed = nil
            return page.takenBack()
        }
        placed = (now, at)
        let (spot, reach) = spot(at, on: map)
        page.placed(spot, reach)
    }

    /// A place on the screen as one on the ground, and the metres that a finger covers there.
    private func spot(_ place: CGPoint, on map: TrailMapView) -> (MapPlace, reach: Double) {
        let here = map.convert(place, toCoordinateFrom: map)
        let beside = map.convert(CGPoint(x: place.x + 22, y: place.y), toCoordinateFrom: map)
        let reach = MKMapPoint(here).distance(to: MKMapPoint(beside))
        return (MapPlace(latitude: here.latitude, longitude: here.longitude), reach)
    }
}

extension TrailMapKeeper: MKMapViewDelegate {
    func mapView(_ map: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
        guard let lines = overlay as? Lines else { return MKOverlayRenderer(overlay: overlay) }
        let renderer = MKMultiPolylineRenderer(multiPolyline: lines)
        let (color, width): (Color, CGFloat) = switch lines.look {
        case .edge: (.routeEdge.opacity(0.75), 6)
        case .path, .track: (.accent, 3)
        case .walkedPath, .walkedTrack: (.quiet, 3)
        case .chosenEdge: (.routeEdge, 9)
        case .chosen: (.route, 5)
        // Gaps in the line below it.
        case .straight: (.routeEdge, 5)
        case .ahead: (.route.opacity(0.7), 4)
        }
        // The drawing happens elsewhere, where nobody knows whether it is dark.
        renderer.strokeColor = UIColor(color).resolvedColor(with: map.traitCollection)
        renderer.lineWidth = width
        renderer.lineCap = .round
        renderer.lineJoin = .round
        if lines.look == .track || lines.look == .walkedTrack { renderer.lineDashPattern = [6, 6] }
        if lines.look == .straight || lines.look == .ahead {
            renderer.lineDashPattern = [5, 9]
            renderer.lineCap = lines.look == .ahead ? .round : .butt
        }
        if page.chosen != nil, all.contains(where: { $0 === lines }) { renderer.alpha = 0.4 }
        return renderer
    }

    func mapView(_ map: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
        guard let spot = annotation as? Spot else { return nil }
        let view = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
        view.image = Self.dot(map.traitCollection, size: spot.kind == .main ? 23 : 15)
        view.displayPriority = .required
        view.collisionMode = .none
        view.zPriority = spot.kind == .main ? .max : .defaultUnselected
        view.isUserInteractionEnabled = false
        return view
    }

    /// A touch is answered by its dot, which jumps up under the finger.
    func mapView(_: MKMapView, didAdd views: [MKAnnotationView]) {
        guard page.drawn != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        for view in views where view.annotation is Spot {
            view.transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
            UIView.animate(springDuration: 0.35, bounce: 0.45) { view.transform = .identity }
        }
    }

    func mapView(_ map: MKMapView, regionDidChangeAnimated animated: Bool) {
        let free = map.bounds.inset(by: map.layoutMargins)
        guard !free.isEmpty else { return }
        let land = TrailRegion(map.convert(free, toRegionFrom: map))
        // Not while SwiftUI is still putting the page together.
        Task { page.moved(land) }
    }

    func mapViewDidFinishRenderingMap(_ map: MKMapView, fullyRendered: Bool) {
        guard isUnfinished, fullyRendered else { return }
        isUnfinished = false
        Show.unfinished -= 1
    }

    /// The same dot as on a route's round map.
    private static func dot(_ traits: UITraitCollection, size: CGFloat) -> UIImage {
        let size = CGSize(width: size, height: size)
        return UIGraphicsImageRenderer(size: size).image { context in
            let whole = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 1)
            UIColor(Color.ground).resolvedColor(with: traits).setFill()
            context.cgContext.fillEllipse(in: whole)
            let ink = UIColor(Color.ink).resolvedColor(with: traits)
            ink.setStroke()
            context.cgContext.setLineWidth(2)
            context.cgContext.strokeEllipse(in: whole)
            ink.setFill()
            context.cgContext.fillEllipse(in: whole.insetBy(dx: size.width * 0.22, dy: size.width * 0.22))
        }
    }
}

extension TrailMapKeeper: UIGestureRecognizerDelegate {
    func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }
}

extension TrailRegion {
    var rect: MKMapRect {
        let corner = MKMapPoint(CLLocationCoordinate2D(latitude: north, longitude: west))
        let other = MKMapPoint(CLLocationCoordinate2D(latitude: south, longitude: east))
        return MKMapRect(x: corner.x, y: corner.y, width: other.x - corner.x, height: other.y - corner.y)
    }
}
