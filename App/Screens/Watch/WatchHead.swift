import Faces
import ScreenData
import SwiftUI

/// The watch as it looks now, with the name of its face. A touch opens the faces.
struct WatchHead: View {
    var book: Book
    var open: () -> Void
    var drawn: () -> Void

    @Environment(\.displayScale) private var scale

    var body: some View {
        // While the face on the watch is not known, the one that would go there, and no name that says otherwise.
        let shown: FaceDesign? = book.faces.shown(book.faceApp)
        let picture: FaceDesign? = shown ?? book.faces.design(book.faces.status.chosen) ?? book.faces.designs.first
        if let picture {
            Button(action: open) {
                VStack(spacing: 10) {
                    watch(picture)
                    name(shown)
                }
                .frame(maxWidth: .infinity).contentShape(.rect)
            }
            .buttonStyle(PressStyle())
            .accessibilityElement(children: .combine)
        }
    }

    private func watch(_ design: FaceDesign) -> some View {
        let isAway: Bool = !book.watch.isConnected
        return LiveFace(book: book, design: design, part: .whole, glass: WatchPart.whole.display(within: 270, scale)) { _ in drawn() }
            .saturation(isAway ? 0.2 : 1).opacity(isAway ? 0.6 : 1)
            .animation(.settle, value: isAway)
            .modifier(Stand())
    }

    private func name(_ shown: FaceDesign?) -> some View {
        HStack(spacing: 6) {
            Text(shown?.name ?? "Faces").fontWeight(.semibold).foregroundStyle(Color.ink)
            if let fact: String = book.watch.fact { Text(fact).foregroundStyle(Color.ink2) }
            Chevron()
        }
        .lineLimit(1)
    }
}

/// A dark watch stands in a soft light, or it would drown in a dark page. On a light one it throws a shadow.
private struct Stand: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let isDark = scheme == .dark
        content
            .shadow(color: isDark ? .clear : .ink.opacity(0.28), radius: 14, y: 13)
            .background {
                RadialGradient(colors: [.accent.opacity(isDark ? 0.24 : 0.12), .accent.opacity(0)], center: .center, startRadius: 0,
                               endRadius: 190)
                    .frame(width: 380, height: 380)
            }
    }
}

/// What the watch has left: the percentage, how long that lasts once the app knows, and a line cut into those days.
struct BatteryCard: View {
    var percent: Int
    var page: BatteryPage?
    /// What the connection does, where no picture of the watch says it.
    var fact: String?
    var open: () -> Void

    var body: some View {
        let card = VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    figure
                    Spacer(minLength: 0)
                    words
                }
                VStack(alignment: .leading, spacing: 4) { figure; words }
            }
            ChargeLine(percent: percent, days: page?.daysLeft)
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
        Group {
            if page != nil { Button(action: open) { card.contentShape(.rect) }.buttonStyle(PressStyle()) } else { card }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery")
        .accessibilityValue([Optional("\(percent)%"), page?.left, fact].compactMap(\.self).joined(separator: ", "))
        .accessibilityAddTraits(page != nil ? .isButton : [])
    }

    private var figure: some View {
        let sign = Text("%").font(.head(22)).foregroundStyle(Color.ink2)
        return Text("\(Text("\(percent)").foregroundStyle(Color.ink))\(sign)")
            .font(.head(34, like: .largeTitle)).tracking(-0.7).monospacedDigit().titleSize()
            .contentTransition(.numericText(value: Double(percent))).animation(.settle, value: percent)
    }

    private var words: some View {
        HStack(spacing: 6) {
            if let fact { Text(fact).foregroundStyle(Color.ink2) }
            if let page {
                Text(page.left).fontWeight(.semibold).foregroundStyle(Color.ink)
                Chevron()
            }
        }
    }
}

/// A line as long as the charge, cut into the days it still lasts.
private struct ChargeLine: View {
    var percent: Int
    var days: Int?

    private static let height: CGFloat = 14, gap: CGFloat = 2

    var body: some View {
        GeometryReader { space in
            let width: CGFloat = max(Self.height, space.size.width * CGFloat(percent) / 100)
            // A piece too narrow to be told from the next says nothing.
            let pieces: Int = min(max(days ?? 1, 1), max(1, Int(width / 6)))
            HStack(spacing: Self.gap) {
                ForEach(0..<pieces, id: \.self) { _ in RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color) }
            }
            .frame(width: width)
        }
        .frame(height: Self.height)
        .background(Color.raised)
        .clipShape(.capsule)
        .animation(.settle, value: percent)
    }

    private var color: Color { percent <= 10 ? .bad : percent <= 20 ? .sun : .energy }
}

private extension BatteryPage {
    var left: String { daysLeft == 1 ? "1 day left" : "\(daysLeft) days left" }
}

extension Book.Watch {
    /// What the connection does, where it is not simply there.
    var fact: String? {
        isSyncing ? "Syncing" : isConnecting ? "Connecting" : isConnected ? nil : "Not connected"
    }
}
