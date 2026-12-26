import MapKit
import ScreenData
import SwiftUI

private extension Place {
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

/// What the full map of one activity draws. Made once; a finger on the way changes none of it.
final class TripDrawing {
    /// A sign at a place of the way.
    struct Sign {
        enum Kind {
            case start, finish, loop
            case rest
            /// With its height, which stands below the sign where a break's sign is near above it.
            case peak(String, isBelow: Bool)
            case mark(Int)
        }

        var kind: Kind
        var place: Place
        /// What a touch on it says, and what is read out.
        var words: String
    }

    /// The walked way, its points evenly along it.
    let way: [Place]
    /// The saved route it was on.
    let trail: [Place]
    let signs: [Sign]
    let marks: [Sign]
    /// Metres of a mile or a kilometre.
    let unit: Double
    /// The way cut by colour, for each measure that colours it.
    let pieces: [Strip.Kind: [Int: [[Place]]]]
    let plain: [Int: [[Place]]]

    init(_ page: ActivityPage, words: Words, trail: [Place], measures: [Strip.Kind]) {
        way = page.moments.compactMap(\.place)
        self.trail = trail
        unit = words.isImperial ? 1609.344 : 1000
        pieces = Dictionary(uniqueKeysWithValues: measures.map { ($0, page.wayPieces(shades: page.shades($0))) })
        plain = page.wayPieces(shades: [])
        var signs: [Sign] = []
        if let first = way.first, let last = way.last {
            if page.endsAtStart {
                signs.append(Sign(kind: .loop, place: first, words: "Start and end"))
            } else {
                signs.append(Sign(kind: .start, place: first, words: "Start"))
                signs.append(Sign(kind: .finish, place: last, words: "End"))
            }
        }
        let breaks = page.stops.filter(\.isBreak)
        signs += breaks.map { stop in
            Sign(kind: .rest, place: stop.place, words: "\(words.length(stop.seconds / 60)), \(words.time(stop.start))")
        }
        if let top = page.highestPoint {
            let height = words.height(top.metres)
            // Near at the zoom that shows the whole way: a twentieth of its length.
            let isBelow = breaks.contains {
                $0.place.latitude >= top.place.latitude && $0.place.metres(to: top.place) < page.metres / 20
            }
            signs.append(Sign(kind: .peak(height, isBelow: isBelow), place: top.place, words: "Highest point, \(height)"))
        }
        self.signs = signs
        let name = words.isImperial ? "Mile" : "Kilometre"
        marks = page.marks(unit: unit).map { Sign(kind: .mark($0.number), place: $0.place, words: "\(name) \($0.number)") }
    }
}

/// Apple's map as the trail finder has it, with the whole way of one activity on it.
struct TripMap: UIViewRepresentable {
    var drawing: TripDrawing
    /// What the way is coloured by.
    var measure: Strip.Kind?
    /// The place under the finger.
    var dot: Place?
    /// What covers the map at its top and bottom.
    var covered: (top: CGFloat, bottom: CGFloat)
    var isSatellite: Bool
    /// Counts up for every press of "whole way".
    var wholeAsked: Int
    /// A touch on the way, 0 to 1 along it.
    var touched: (Double) -> Void
    /// The person moved the map.
    var moved: () -> Void

    func makeCoordinator() -> TripMapKeeper { TripMapKeeper(self) }

    func makeUIView(context: Context) -> LaidOutMapView {
        let map = LaidOutMapView()
        context.coordinator.furnish(map)
        return map
    }

    func updateUIView(_ map: LaidOutMapView, context: Context) {
        context.coordinator.show(self, on: map)
    }
}

@MainActor
final class TripMapKeeper: NSObject {
    private enum Look { case trailEdge, trail, wayEdge, shade(Int) }

    private final class Lines: MKMultiPolyline {
        var look = Look.wayEdge
    }

    private final class Pin: NSObject, MKAnnotation {
        @objc dynamic var coordinate: CLLocationCoordinate2D
        /// Nil for the dot under the finger.
        let sign: TripDrawing.Sign?
        /// What the callout of a break says.
        let title: String?

        init(_ sign: TripDrawing.Sign) {
            (self.sign, coordinate) = (sign, sign.place.coordinate)
            if case .rest = sign.kind { title = sign.words } else { title = nil }
        }

        init(dot place: Place) { (sign, title, coordinate) = (nil, nil, place.coordinate) }
    }

    private var view: TripMap
    private var colored: [Lines] = []
    private var under: [Lines] = []
    private var dot: Pin?
    private var signs: [Pin] = []
    private var marks: [Int: Pin] = [:]
    private var hasStarted = false
    private var isMoved = false
    /// For the pictures: the map is not drawn yet.
    private var isUnfinished = false

    init(_ view: TripMap) { self.view = view }

    func furnish(_ map: LaidOutMapView) {
        map.delegate = self
        map.preferredConfiguration = FootMap.style(isSatellite: view.isSatellite)
        map.isPitchEnabled = false
        map.standUnderButtons(compassBelow: 116)
        let touch = UITapGestureRecognizer(target: self, action: #selector(touch(_:)))
        let twice = UITapGestureRecognizer(target: self, action: #selector(move(_:)))
        twice.numberOfTapsRequired = 2
        touch.require(toFail: twice)  // two are the map's own: closer
        // Beside the map's own, only to know that the person moved it.
        let hands = [UIPanGestureRecognizer(), UIPinchGestureRecognizer(), UIRotationGestureRecognizer()]
        for hand in hands { hand.addTarget(self, action: #selector(move(_:))) }
        for gesture in [twice, touch] + hands {
            gesture.delegate = self
            gesture.cancelsTouchesInView = false
            map.addGestureRecognizer(gesture)
        }
        map.registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) {
            [weak self] (map: LaidOutMapView, _: UITraitCollection) in self?.drawAgain(on: map)
        }
        isUnfinished = true
        Show.unfinished += 1
    }

    // MARK: Following the page

    func show(_ view: TripMap, on map: LaidOutMapView) {
        let last = self.view
        self.view = view
        guard hasStarted else {
            if map.bounds.isEmpty {
                map.whenLaidOut = { [weak self, weak map] in
                    guard let self, let map else { return }
                    self.start(on: map)
                }
            } else {
                start(on: map)
            }
            return
        }
        if view.isSatellite != last.isSatellite {
            map.preferredConfiguration = FootMap.style(isSatellite: view.isSatellite)
            drawAgain(on: map)
        } else if view.measure != last.measure {
            drawColors(on: map)
        }
        if view.covered != last.covered {
            cover(map)
            if !isMoved { showWhole(on: map, isAnimated: false) }
        }
        if view.wholeAsked != last.wholeAsked {
            isMoved = false
            showWhole(on: map, isAnimated: true)
        }
        if view.dot != last.dot { moveDot(on: map) }
    }

    private func start(on map: LaidOutMapView) {
        hasStarted = true
        cover(map)
        drawAll(on: map)
        signs = view.drawing.signs.map(Pin.init)
        map.addAnnotations(signs)
        moveDot(on: map)
        showWhole(on: map, isAnimated: false)
        #if DEBUG
        // For the pictures: what a touch on the first break says.
        if Show.asked.page == "tripbreak", let rest = signs.first(where: { $0.title != nil }) {
            map.selectAnnotation(rest, animated: false)
        }
        #endif
    }

    private func cover(_ map: LaidOutMapView) {
        map.layoutMargins = UIEdgeInsets(top: view.covered.top, left: 0, bottom: view.covered.bottom, right: 0)
    }

    /// The whole way in what is free of the map, north up.
    private func showWhole(on map: LaidOutMapView, isAnimated: Bool) {
        let way = view.drawing.way
        guard way.count > 1 else { return }
        let rect = Self.line(way).boundingMapRect
        map.setVisibleMapRect(rect, edgePadding: UIEdgeInsets(top: 28, left: 36, bottom: 28, right: 36),
                              animated: isAnimated && !UIAccessibility.isReduceMotionEnabled)
    }

    // MARK: Drawing

    private func drawAgain(on map: LaidOutMapView) {
        drawAll(on: map)
        let pins = signs + marks.values + [dot].compactMap(\.self)
        map.removeAnnotations(pins)
        map.addAnnotations(pins)
    }

    private func drawAll(on map: LaidOutMapView) {
        map.removeOverlays(under + colored)
        let drawing = view.drawing
        under = []
        if drawing.trail.count > 1 {
            under = [lines([drawing.trail], .trailEdge), lines([drawing.trail], .trail)]
        }
        under.append(lines([drawing.way], .wayEdge))
        map.addOverlays(under, level: .aboveRoads)
        colored = []
        drawColors(on: map)
    }

    private func drawColors(on map: LaidOutMapView) {
        let old = colored
        let pieces = view.measure.flatMap { view.drawing.pieces[$0] } ?? view.drawing.plain
        colored = pieces.sorted { $0.key < $1.key }.map { lines($0.value, .shade($0.key)) }
        // The new ones before the old leave, so that the way does not blink.
        map.addOverlays(colored, level: .aboveRoads)
        map.removeOverlays(old)
    }

    private func lines(_ pieces: [[Place]], _ look: Look) -> Lines {
        let lines = Lines(pieces.map(Self.line))
        lines.look = look
        return lines
    }

    private static func line(_ places: [Place]) -> MKPolyline {
        let coordinates = places.map(\.coordinate)
        return MKPolyline(coordinates: coordinates, count: coordinates.count)
    }

    private func moveDot(on map: LaidOutMapView) {
        guard let place = view.dot else {
            dot.map(map.removeAnnotation)
            return dot = nil
        }
        if let dot {
            dot.coordinate = place.coordinate
        } else {
            let pin = Pin(dot: place)
            map.addAnnotation(pin)
            dot = pin
        }
        keepInSight(place.coordinate, on: map)
    }

    /// The map moves only as far as the dot would otherwise leave what is free of it.
    private func keepInSight(_ coordinate: CLLocationCoordinate2D, on map: LaidOutMapView) {
        let free = map.bounds.inset(by: map.layoutMargins).insetBy(dx: 24, dy: 24)
        guard !free.isEmpty else { return }
        let at = map.convert(coordinate, toPointTo: map)
        guard !free.contains(at) else { return }
        let dx = at.x - min(max(at.x, free.minX), free.maxX), dy = at.y - min(max(at.y, free.minY), free.maxY)
        let centre = map.convert(map.centerCoordinate, toPointTo: map)
        let next = map.convert(CGPoint(x: centre.x + dx, y: centre.y + dy), toCoordinateFrom: map)
        map.setCenter(next, animated: hypot(dx, dy) > 80 && !UIAccessibility.isReduceMotionEnabled)
        isMoved = true
        view.moved()
    }

    /// Every mile or kilometre, as far as they do not crowd at this zoom.
    private func showMarks(on map: LaidOutMapView) {
        let all = view.drawing.marks
        guard !all.isEmpty, !map.bounds.isEmpty, map.visibleMapRect.width > 0 else { return }
        let free = map.bounds.inset(by: map.layoutMargins)
        let inSight = all.compactMap { sign -> Int? in
            guard case .mark(let number) = sign.kind, free.contains(map.convert(sign.place.coordinate, toPointTo: map))
            else { return nil }
            return number
        }
        let metresAPoint = map.visibleMapRect.width / map.bounds.width
            * MKMetersPerMapPointAtLatitude(map.centerCoordinate.latitude)
        let step = ActivityPage.markStep(inSight: inSight, pointsApart: view.drawing.unit / metresAPoint)
        for sign in all {
            guard case .mark(let number) = sign.kind else { continue }
            let isWanted = step.map { number % $0 == 0 } ?? false
            if isWanted, marks[number] == nil {
                let pin = Pin(sign)
                marks[number] = pin
                map.addAnnotation(pin)
            } else if !isWanted, let pin = marks.removeValue(forKey: number) {
                map.removeAnnotation(pin)
            }
        }
    }

    // MARK: Touches

    @objc private func move(_ gesture: UIGestureRecognizer) {
        guard gesture.state == .began || gesture is UITapGestureRecognizer && gesture.state == .ended, !isMoved
        else { return }
        isMoved = true
        view.moved()
    }

    @objc private func touch(_ touch: UITapGestureRecognizer) {
        guard let map = touch.view as? LaidOutMapView else { return }
        let at = touch.location(in: map), way = view.drawing.way
        guard way.count > 1 else { return }
        var best = (off: LaidOutMapView.reach, share: -1.0)
        var from = map.convert(way[0].coordinate, toPointTo: map)
        for i in 1..<way.count {
            let to = map.convert(way[i].coordinate, toPointTo: map)
            let dx = to.x - from.x, dy = to.y - from.y, square = dx * dx + dy * dy
            let along = square > 0 ? min(max(((at.x - from.x) * dx + (at.y - from.y) * dy) / square, 0), 1) : 0
            let off = hypot(from.x + dx * along - at.x, from.y + dy * along - at.y)
            if off <= best.off { best = (off, (Double(i - 1) + along) / Double(way.count - 1)) }
            from = to
        }
        if best.share >= 0 { view.touched(best.share) }
    }
}

extension TripMapKeeper: MKMapViewDelegate {
    func mapView(_ map: MKMapView, rendererFor overlay: any MKOverlay) -> MKOverlayRenderer {
        guard let lines = overlay as? Lines else { return MKOverlayRenderer(overlay: overlay) }
        let renderer = MKMultiPolylineRenderer(multiPolyline: lines)
        let traits = map.traitCollection
        // The drawing happens elsewhere, where nobody knows whether it is dark.
        func resolved(_ color: Color) -> UIColor { UIColor(color).resolvedColor(with: traits) }
        let isStrong = traits.accessibilityContrast == .high
        switch lines.look {
        case .trailEdge: (renderer.strokeColor, renderer.lineWidth) = (resolved(.routeEdge), 15)
        case .trail:
            (renderer.strokeColor, renderer.lineWidth) = (resolved(.accent).withAlphaComponent(isStrong ? 0.6 : 0.35), 10)
        case .wayEdge: (renderer.strokeColor, renderer.lineWidth) = (resolved(.routeEdge), 8)
        case .shade(let shade):
            renderer.lineWidth = 4.5
            switch view.measure {
            case .speed:
                renderer.strokeColor = Self.blend(resolved(.quiet), resolved(.accent),
                                                  Double(shade) / Double(ActivityPage.paceShades - 1))
            case .some(let kind): renderer.strokeColor = resolved(WayShade.color(kind, shade))
            case nil: renderer.strokeColor = resolved(.route)
            }
        }
        renderer.lineCap = .round
        renderer.lineJoin = .round
        return renderer
    }

    private static func blend(_ from: UIColor, _ to: UIColor, _ share: Double) -> UIColor {
        var a = (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0), a: CGFloat(0)), b = a
        from.getRed(&a.r, green: &a.g, blue: &a.b, alpha: &a.a)
        to.getRed(&b.r, green: &b.g, blue: &b.b, alpha: &b.a)
        return UIColor(red: a.r + (b.r - a.r) * share, green: a.g + (b.g - a.g) * share,
                       blue: a.b + (b.b - a.b) * share, alpha: a.a + (b.a - a.a) * share)
    }

    func mapView(_ map: MKMapView, viewFor annotation: any MKAnnotation) -> MKAnnotationView? {
        guard let pin = annotation as? Pin else { return nil }
        let view = MKAnnotationView(annotation: annotation, reuseIdentifier: nil)
        let traits = map.traitCollection
        view.collisionMode = .circle
        view.displayPriority = .required
        view.isAccessibilityElement = true
        view.accessibilityLabel = pin.sign?.words
        switch pin.sign?.kind {
        case nil:
            view.image = FootMap.dot(traits, size: 23)
            view.zPriority = .max
            view.collisionMode = .none
            view.isAccessibilityElement = false
            view.isEnabled = false
        case .start: view.image = TripSigns.disc("play.fill", traits)
        case .finish, .loop: view.image = TripSigns.disc("flag.checkered", traits)
        case .rest:
            view.image = TripSigns.disc("pause.fill", traits, room: 44)
            view.canShowCallout = true
            view.zPriority = .init(rawValue: 750)
        case .peak(let height, let isBelow):
            view.image = TripSigns.peak(height, isBelow: isBelow, traits)
            // The disc stands on the place, its height to one side of it.
            let onPlace = (view.image?.size.height ?? 0) / 2 - TripSigns.size / 2
            view.centerOffset = CGPoint(x: 0, y: isBelow ? onPlace : -onPlace)
            view.collisionMode = .rectangle
            view.zPriority = .init(rawValue: 700)
        case .mark(let number):
            view.image = TripSigns.number(number, traits)
            // Gives way to every other sign.
            view.displayPriority = .defaultLow
            view.zPriority = .min
        }
        if case .rest = pin.sign?.kind {} else { view.isEnabled = false }
        return view
    }

    func mapView(_ map: MKMapView, regionDidChangeAnimated animated: Bool) {
        guard let map = map as? LaidOutMapView, hasStarted else { return }
        showMarks(on: map)
    }

    func mapViewDidFinishRenderingMap(_ map: MKMapView, fullyRendered: Bool) {
        guard isUnfinished, fullyRendered else { return }
        isUnfinished = false
        Show.unfinished -= 1
    }
}

extension TripMapKeeper: UIGestureRecognizerDelegate {
    func gestureRecognizer(_: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer) -> Bool { true }

    /// A touch on a sign is the sign's.
    func gestureRecognizer(_: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let here = view, !(here is MKMapView) {
            if here is MKAnnotationView { return false }
            view = here.superview
        }
        return true
    }
}

/// The signs on the map, drawn in the colours of the look.
@MainActor
enum TripSigns {
    static let size = 26.0

    private static func color(_ color: Color, _ traits: UITraitCollection) -> UIColor {
        UIColor(color).resolvedColor(with: traits)
    }

    private static func circle(in rect: CGRect, _ context: CGContext, _ traits: UITraitCollection) {
        color(.ground, traits).setFill()
        context.fillEllipse(in: rect)
        color(.ink, traits).setStroke()
        context.setLineWidth(1.5)
        context.strokeEllipse(in: rect.insetBy(dx: 0.75, dy: 0.75))
    }

    private static func symbol(_ name: String, centredAt centre: CGPoint, _ traits: UITraitCollection) {
        let style = UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
        guard let image = UIImage(systemName: name, withConfiguration: style)?
            .withTintColor(color(.ink, traits), renderingMode: .alwaysOriginal) else { return }
        image.draw(at: CGPoint(x: centre.x - image.size.width / 2, y: centre.y - image.size.height / 2))
    }

    /// A symbol in a disc; `room` around it makes it easier to touch.
    static func disc(_ name: String, _ traits: UITraitCollection, room: CGFloat = size) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: room, height: room)).image { context in
            let disc = CGRect(x: (room - size) / 2, y: (room - size) / 2, width: size, height: size).insetBy(dx: 1, dy: 1)
            circle(in: disc, context.cgContext, traits)
            symbol(name, centredAt: CGPoint(x: room / 2, y: room / 2), traits)
        }
    }

    static func number(_ number: Int, _ traits: UITraitCollection) -> UIImage {
        let side = 20.0
        let text = "\(number)" as NSString
        let style: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedDigitSystemFont(ofSize: 10, weight: .bold), .foregroundColor: color(.ink, traits),
        ]
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            circle(in: CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: 1, dy: 1), context.cgContext, traits)
            let size = text.size(withAttributes: style)
            text.draw(at: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2), withAttributes: style)
        }
    }

    /// The highest point: its height in a small plate over a disc with a mountain.
    static func peak(_ height: String, isBelow: Bool, _ traits: UITraitCollection) -> UIImage {
        let text = height as NSString
        let font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color(.ink, traits)]
        let words = text.size(withAttributes: style)
        let plate = CGSize(width: ceil(words.width) + 14, height: ceil(words.height) + 6)
        let whole = CGSize(width: max(plate.width, size), height: plate.height + 3 + size)
        return UIGraphicsImageRenderer(size: whole).image { context in
            let rect = CGRect(x: (whole.width - plate.width) / 2, y: isBelow ? size + 3 : 0,
                              width: plate.width, height: plate.height)
            color(.ground, traits).setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: plate.height / 2).fill()
            text.draw(at: CGPoint(x: rect.midX - words.width / 2, y: rect.midY - words.height / 2), withAttributes: style)
            let disc = CGRect(x: (whole.width - size) / 2, y: isBelow ? 0 : plate.height + 3, width: size, height: size)
                .insetBy(dx: 1, dy: 1)
            circle(in: disc, context.cgContext, traits)
            symbol("mountain.2.fill", centredAt: CGPoint(x: disc.midX, y: disc.midY), traits)
        }
    }
}
