import MapKit
import SwiftUI

// What the maps that fill the screen share.

/// Tells once when it has its size: only then land can be fitted into it.
final class LaidOutMapView: MKMapView {
    var whenLaidOut: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty, let whenLaidOut else { return }
        self.whenLaidOut = nil
        whenLaidOut()
    }

    /// The margins are what covers it, and say so by themselves. The compass sits below the round buttons.
    func standUnderButtons(compassBelow: CGFloat = 112) {
        insetsLayoutMarginsFromSafeArea = false
        showsCompass = false
        let compass = MKCompassButton(mapView: self)
        compass.compassVisibility = .adaptive
        compass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(compass)
        NSLayoutConstraint.activate([
            compass.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
            compass.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: compassBelow),
        ])
    }

    /// How far a finger reaches around a place on the screen.
    static let reach: CGFloat = 22
}

/// The map of the trail finder, which the other full maps of a walk share: calm, with what matters on foot, or
/// pictures from above.
@MainActor
enum FootMap {
    static func style(isSatellite: Bool) -> MKMapConfiguration {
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

    private static let places = MKPointOfInterestFilter(including: [.parking, .hiking, .campground, .nationalPark, .park])

    /// The same dot as on a route's round map.
    static func dot(_ traits: UITraitCollection, size: CGFloat) -> UIImage {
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

/// A round button that floats, or a part of one that holds several.
struct RoundGlass: ViewModifier {
    var isAlone = true

    func body(content: Content) -> some View {
        let button = content.labelStyle(.iconOnly).font(.system(size: 18, weight: .medium)).foregroundStyle(Color.ink)
            .buttonStyle(RoundStyle())
        if isAlone { button.glassEffect(.regular.interactive(), in: .circle) } else { button }
    }

    private struct RoundStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.frame(width: 46, height: 46).contentShape(.circle).opacity(configuration.isPressed ? 0.6 : 1)
        }
    }
}

/// What a panel over a map stands on. Glass alone takes the map's colours, whatever they are, and the words on it lose
/// theirs.
struct PanelGround: View {
    var body: some View { Color.ground.opacity(0.86).background(.ultraThinMaterial) }
}
