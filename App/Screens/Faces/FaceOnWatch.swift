import Faces
import SwiftUI

// The views of this folder are cut small and their types written out: in one piece Apple's compiler gives up on them.

/// The watch's display, in points: always a whole number of screen pixels for each of its own, so that it stays sharp.
enum Glass {
    /// The case beside its display.
    static let casing: CGFloat = 304 / 235

    /// The largest display whose case is no wider than `width`.
    static func size(caseWidth width: CGFloat, _ scale: CGFloat) -> CGFloat {
        let pixels = CGFloat(FacePicture.size)
        return max(1, (width / casing * scale / pixels).rounded(.down)) * pixels / scale
    }
}

/// The watch around a picture of its display. `glass` is the width of the display.
struct FaceOnWatch: View {
    var picture: FacePicture?
    var glass: CGFloat

    private static let casing = Color(0x0C0B12, 0x0C0B12)
    private static let rim = Color(0x35324A, 0x35324A)

    var body: some View {
        let size: CGFloat = glass * Glass.casing
        ZStack {
            ForEach(WatchButton.all) { button in nub(button, size) }
            Circle().fill(Self.casing)
            Circle().strokeBorder(Self.rim, lineWidth: size * 0.018)
            display
            window
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private struct WatchButton: Identifiable {
        /// Degrees clockwise from the right.
        var id: Double
        static let all: [WatchButton] = [-28, 28, 152, 180, 208].map { WatchButton(id: $0) }
    }

    private func nub(_ button: WatchButton, _ size: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: size * 0.012, style: .continuous).fill(Self.rim)
            .frame(width: size * 0.05, height: size * 0.1)
            .offset(x: size * 0.497)
            .rotationEffect(.degrees(button.id))
    }

    private var display: some View {
        ZStack {
            if let picture {
                Image(decorative: picture.image, scale: 1).interpolation(.none).resizable()
                    .id(ObjectIdentifier(picture)).transition(.opacity)
            }
        }
        .frame(width: glass, height: glass)
        .animation(.easeInOut(duration: 0.15), value: picture.map { ObjectIdentifier($0) })
    }

    /// The ring around the small round window at the top right.
    private var window: some View {
        let pixel: CGFloat = glass / CGFloat(FacePicture.size)
        let middle = CGFloat(FacePicture.size) / 2
        return Circle().stroke(Self.rim, lineWidth: 2 * pixel)
            .frame(width: 65 * pixel, height: 65 * pixel)
            .offset(x: (144 - middle) * pixel, y: (31 - middle) * pixel)
    }
}

/// A design as the watch would show it now, with the person's choices. The picture before stays until the new one is there.
struct LiveFace: View {
    var book: Book
    var design: FaceDesign
    var glass: CGFloat
    var drawn: (FacePicture) -> Void = { _ in }

    @State private var picture: FacePicture?

    var body: some View {
        TimelineView(.everyMinute) { _ in face(book.faces.order(design, minute: book.now)) }
    }

    private func face(_ order: FaceOrder) -> some View {
        FaceOnWatch(picture: picture, glass: glass)
            .task(id: order) {
                guard order.data > 0, let made = await book.faces.painter.picture(order) else { return }
                picture = made
                drawn(made)
            }
    }
}

/// Keeps the pictures' readings and the source's designs current while a page with faces is open.
struct FeedsFaces: ViewModifier {
    private struct Cue: Equatable {
        var edition: Book.Edition
        var isOn: Bool
        var hasCalendar: Bool
        var percent: Int?
        var isPaired: Bool
        /// Back from another app, where values of the home may have been marked.
        var isFront: Bool
    }

    var book: Book

    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        let cue = Cue(edition: book.edition, isOn: book.takesFaces, hasCalendar: book.hasCalendar, percent: book.watch.battery,
                      isPaired: book.watch.home != .notSetUp, isFront: phase == .active)
        let list: URL? = book.faceApp?.offer?.faces
        content
            .task(id: cue) { if cue.isOn { await book.readForFaces() } }
            .task(id: list) { await book.faces.load(list) }
    }
}
