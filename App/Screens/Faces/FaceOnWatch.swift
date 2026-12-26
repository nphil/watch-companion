import Faces
import SwiftUI

// The views of this folder are cut small and their types written out: in one piece Apple's compiler gives up on them.

/// How much of the watch a picture shows. Sizes are in pixels of its display.
enum WatchPart {
    /// With its case and the ends of its strap.
    case whole
    /// The round glass in a plain rim: where several stand side by side.
    case disc

    var size: CGSize {
        switch self {
        case .whole: CGSize(width: 380, height: 476)
        case .disc: CGSize(width: 257, height: 257)
        }
    }

    /// How wide the display is, in points, when this part is to be no wider than `width`: always a whole number of screen
    /// pixels for each of its own, so that it stays sharp.
    func display(within width: CGFloat, _ scale: CGFloat) -> CGFloat {
        max(1, (width / size.width * scale).rounded(.down)) * CGFloat(FacePicture.size) / scale
    }
}

/// The watch from the front (`design/watch`) around what its display shows.
struct WatchFront<Display: View>: View {
    var part: WatchPart
    /// The width of the display, from `WatchPart.display`.
    var glass: CGFloat
    @ViewBuilder var display: Display

    var body: some View {
        let unit: CGFloat = glass / CGFloat(FacePicture.size)
        let whole: CGSize = WatchPart.whole.size, size: CGSize = part.size
        let watch = ZStack {
            Image(.watchFront).resizable().interpolation(.high).frame(width: whole.width * unit, height: whole.height * unit)
            display.frame(width: glass, height: glass)
        }
        .frame(width: size.width * unit, height: size.height * unit)
        Group {
            if part == .disc { watch.clipShape(.circle).overlay { rim(3.4 * unit) } } else { watch }
        }
        .accessibilityHidden(true)
    }

    private func rim(_ width: CGFloat) -> some View {
        let light = Color(0x8A8783, 0x8A8783), dark = Color(0x4B4946, 0x4B4946)
        return Circle().strokeBorder(LinearGradient(colors: [light, dark], startPoint: .topLeading, endPoint: .bottomTrailing),
                                     lineWidth: width)
    }
}

/// The watch with a face on it.
struct FaceOnWatch: View {
    var picture: FacePicture?
    var part: WatchPart
    var glass: CGFloat

    var body: some View {
        WatchFront(part: part, glass: glass) {
            ZStack {
                if let picture {
                    Image(decorative: picture.image, scale: 1).interpolation(.none).resizable()
                        .id(ObjectIdentifier(picture)).transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.15), value: picture.map { ObjectIdentifier($0) })
        }
    }
}

/// A design as the watch would show it now, with the person's choices. The picture before stays until the new one is there.
struct LiveFace: View {
    var book: Book
    var design: FaceDesign
    var part: WatchPart
    var glass: CGFloat
    /// Filled in like this instead.
    var wished: WishedFace?
    var drawn: (FacePicture) -> Void = { _ in }

    @State private var picture: FacePicture?

    var body: some View {
        TimelineView(.everyMinute) { _ in face(book.faces.order(design, wished: wished, minute: book.now)) }
    }

    private func face(_ order: FaceOrder) -> some View {
        FaceOnWatch(picture: picture, part: part, glass: glass)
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
