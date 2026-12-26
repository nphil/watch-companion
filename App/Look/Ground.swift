import SwiftUI

/// What every page lies on: the theme's ground with its two lights, and on Today the motif around the clock.
struct Ground: View {
    /// Where the clock stands, in this view. Nil: no motif.
    var clock: CGRect?
    /// The motif ends here, where the sheet begins.
    var foot = 0.0
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = Look.shared.theme(scheme)
        ZStack(alignment: .top) {
            theme.color(.ground)
            GeometryReader { space in
                ZStack { ForEach(Self.lights(space.size)) { light($0, theme) } }
            }
            if let clock, theme.motif != .none {
                Canvas { context, size in MotifDrawing(theme: theme, size: size, clock: clock).draw(&context) }
                    .frame(height: foot).id(theme.id)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private struct Light: Identifiable {
        var id: Theme.Role
        var center: CGPoint
        /// From the middle to where nothing of it is left.
        var across: Double, down: Double
    }

    /// The two lights of a page: ovals that fade out.
    private static func lights(_ size: CGSize) -> [Light] {
        let w = max(size.width, 1), h = max(size.height, 1)
        return [Light(id: .glowA, center: CGPoint(x: 0.04 * w, y: 0), across: 1.2 * 0.72 * w, down: 0.52 * 0.72 * h),
                Light(id: .glowB, center: CGPoint(x: 1.04 * w, y: 0.4 * h), across: 1.05 * 0.74 * w, down: 0.5 * 0.74 * h)]
    }

    private func light(_ light: Light, _ theme: Theme) -> some View {
        EllipticalGradient(colors: [theme.color(light.id, theme.lift), theme.color(light.id, 0)], center: .center)
            .frame(width: light.across * 2, height: light.down * 2).position(light.center)
    }

    /// The same ground without the motif, in a picture of a theme.
    static func draw(_ theme: Theme, _ context: GraphicsContext, _ size: CGSize) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(theme.color(.ground)))
        for light in lights(size) {
            var own = context
            own.translateBy(x: light.center.x, y: light.center.y)
            own.scaleBy(x: light.across, y: light.down)
            let colors = Gradient(colors: [theme.color(light.id, theme.lift), theme.color(light.id, 0)])
            own.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)),
                     with: .radialGradient(colors, center: .zero, startRadius: 0, endRadius: 1))
        }
    }
}
