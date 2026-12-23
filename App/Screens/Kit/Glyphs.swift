import SwiftUI

/// The app's own mark: the ring's night with the sun rising over it.
struct BrandMark: View {
    var size: CGFloat

    var body: some View {
        Canvas { context, _ in
            context.scaleBy(x: size / 24, y: size / 24)
            context.fill(Self.night, with: .color(.accent))
            context.fill(Path(ellipseIn: CGRect(x: 14.5, y: 3.3, width: 6.2, height: 6.2)), with: .color(.sun))
        }
        .frame(width: size, height: size).accessibilityHidden(true)
    }

    /// A disc of radius 9 about (12, 12) without the ground around the sun: radius 5.6 about (17.6, 6.4).
    private static let night: Path = Path(ellipseIn: CGRect(x: 3, y: 3, width: 18, height: 18))
        .subtracting(Path(ellipseIn: CGRect(x: 12.6, y: 0.8, width: 11.2, height: 11.2)))
}

/// The mark small and turning, while a sync runs. Without motion it stands still.
struct SyncGlyph: View {
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var turns = false

    var body: some View {
        ZStack {
            Circle().fill(Color.ink2).frame(width: 9, height: 9)
            Circle().fill(Color.sun).frame(width: 4.4, height: 4.4).offset(x: 6, y: -4.2)
        }
        .frame(width: 20, height: 20)
        .rotationEffect(.degrees(turns ? 360 : 0))
        .animation(isStill ? nil : .linear(duration: 0.9).repeatForever(autoreverses: false), value: turns)
        .onAppear { turns = true }
        .accessibilityLabel("Syncing")
    }
}
