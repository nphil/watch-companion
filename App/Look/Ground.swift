import SwiftUI

/// What every page lies on: the theme's ground with its two lights, and on Today the motif around the clock.
struct Ground: View {
    /// Where the clock stands, in this view. Nil: no motif.
    var clock: CGRect?
    /// The motif ends here, where the sheet begins.
    var foot = 0.0
    /// Another theme than the one in use, for a picture of it.
    var shown: Theme?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let theme = shown ?? Look.shared.theme(scheme)
        ZStack(alignment: .top) {
            theme.color(.ground)
            Lights(theme: theme)
            if let clock, theme.motif != .none {
                Canvas { context, size in MotifDrawing(theme: theme, size: size, clock: clock).draw(&context) }
                    .frame(height: foot).id(theme.id)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private struct Lights: View {
        var theme: Theme

        var body: some View {
            GeometryReader { space in
                let size = space.size, reach = max(size.width, 1)
                ZStack {
                    light(.glowA, UnitPoint(x: 0.04, y: 0), 1.2 * reach * 0.72, 0.52 * size.height * 0.72, size)
                    light(.glowB, UnitPoint(x: 1.04, y: 0.4), 1.05 * reach * 0.74, 0.5 * size.height * 0.74, size)
                }
            }
        }

        /// An oval of light: a round one, stretched.
        private func light(_ role: Theme.Role, _ center: UnitPoint, _ across: Double, _ down: Double, _ size: CGSize) -> some View {
            EllipticalGradient(colors: [theme.color(role, theme.lift), theme.color(role, 0)], center: .center)
                .frame(width: across * 2, height: down * 2)
                .position(x: center.x * size.width, y: center.y * size.height)
        }
    }
}
