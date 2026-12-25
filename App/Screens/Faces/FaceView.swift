import Faces
import SwiftUI

/// One face, large. A touch on a value of the picture opens what can stand there.
struct FaceView: View {
    var book: Book
    var design: FaceDesign
    var openCity: () -> Void

    @Environment(\.displayScale) private var scale
    @State private var zones: [FaceZone] = []
    @State private var slot: String
    @State private var isChoosing = false
    @State private var position = ScrollPosition(edge: .top)

    init(book: Book, design: FaceDesign, openCity: @escaping () -> Void) {
        (self.book, self.design, self.openCity) = (book, design, openCity)
        _slot = State(initialValue: design.slots.first?.id ?? "")
    }

    var body: some View {
        GeometryReader { space in
            let height: CGFloat = space.size.height + space.safeAreaInsets.top + space.safeAreaInsets.bottom
            // The case may run off the screen by a few points: the display is what counts.
            let glass: CGFloat = WatchPart.whole.display(within: min(space.size.width + 14, 0.62 * height), scale)
            ScrollView { content(glass) }.scrollPosition($position)
        }
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle(design.name).navigationBarTitleDisplayMode(.inline)
        .modifier(FeedsFaces(book: book))
        .sheet(isPresented: $isChoosing) { values }
        .task {
            if Show.asked.page == "facevalues" { choose(design.slots.last?.id ?? slot) }
            if Show.asked.page == "facehome" { choose(design.slots.first(where: \.takesHome)?.id ?? slot) }
        }
        .task { await book.faces.watchFace() }
        .settles("face", "facevalues", "facehome", "facesending", "facefirst", when: !zones.isEmpty)
    }

    private func content(_ glass: CGFloat) -> some View {
        VStack(spacing: 0) {
            picture(glass)
            GroundPicker(isBlack: choices.isBlack == true) { book.faces.set(isBlack: $0, of: design.id) }
                .padding(.top, 14)
            TimelineView(.everyMinute) { _ in FaceButton(book: book, design: design) }.padding(.top, 18)
            rows.padding(.top, 26)
        }
        .padding(.horizontal, 16).padding(.bottom, 24)
    }

    private var choices: FaceChoices { book.faces.choices(for: design) }

    /// The watch is as wide as the page, and its strap fades out above and below.
    private func picture(_ glass: CGFloat) -> some View {
        let height: CGFloat = 392 * glass / CGFloat(FacePicture.size)
        let fade: [Gradient.Stop] = [.init(color: .clear, location: 0), .init(color: .black, location: 0.07),
                                     .init(color: .black, location: 0.93), .init(color: .clear, location: 1)]
        return Color.clear.frame(maxWidth: .infinity).frame(height: height)
            .overlay {
                LiveFace(book: book, design: design, part: .whole, glass: glass) { zones = $0.zones }
                    .frame(height: height)
                    .mask { LinearGradient(stops: fade, startPoint: .top, endPoint: .bottom) }
            }
            .overlay {
                FaceZones(zones: zones, glass: glass, chosen: isChoosing ? slot : nil, choose: choose)
                    // The outlines stand on the face, not on the page.
                    .environment(\.colorScheme, choices.isBlack == true ? .dark : .light)
            }
    }

    private var rows: some View {
        Card(inset: 16) {
            ForEach(design.slots) { slot in row(slot) }
            if choices.slots.values.contains("zone") {
                Button(action: openCity) { FaceRow(title: "City", value: book.faces.city.name) }
            }
        }
        .buttonStyle(PressStyle())
    }

    private func row(_ slot: FaceDesign.Slot) -> some View {
        let word: String = choices.slots[slot.id] ?? ""
        return Button { choose(slot.id) } label: { FaceRow(title: slot.name, value: book.faces.title(word)) }
    }

    /// The picture comes into sight first: the list covers only the lower half.
    private func choose(_ slot: String) {
        withAnimation(.settle) { position.scrollTo(edge: .top) }
        self.slot = slot
        isChoosing = true
    }

    @ViewBuilder
    private var values: some View {
        if let slot: FaceDesign.Slot = design.slots.first(where: { $0.id == slot }) {
            FaceValuesSheet(book: book, design: design, slot: slot)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
    }
}

/// A row of the face page: a place on the face, and what stands there.
private struct FaceRow: View {
    var title: String
    var value: String

    var body: some View {
        HStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    name.lineLimit(1)
                    Spacer(minLength: 0)
                    text.lineLimit(1)
                }
                VStack(alignment: .leading, spacing: 2) { name; text }.frame(maxWidth: .infinity, alignment: .leading)
            }
            Chevron()
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60).contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var name: some View { Text(title).foregroundStyle(Color.ink) }
    private var text: some View { Text(value).foregroundStyle(Color.ink2) }
}

/// The places on the picture that can be changed, each at least a finger wide. For VoiceOver the rows below do the same.
private struct FaceZones: View {
    var zones: [FaceZone]
    var glass: CGFloat
    var chosen: String?
    var choose: (String) -> Void

    var body: some View {
        // The small ones lie on top of the large ones.
        let sorted: [FaceZone] = zones.sorted { $0.w * $0.h > $1.w * $1.h }
        ZStack {
            ForEach(sorted) { zone in button(zone) }
        }
        .frame(width: glass, height: glass)
        .accessibilityHidden(true)
    }

    private func button(_ zone: FaceZone) -> some View {
        let pixel: CGFloat = glass / CGFloat(FacePicture.size), isRound: Bool = zone.round == true, isChosen: Bool = zone.slot == chosen
        let width: CGFloat = (isRound ? Self.ring : zone.w) * pixel, height: CGFloat = (isRound ? Self.ring : zone.h) * pixel
        let middle = CGPoint(x: (zone.x + zone.w / 2) * pixel, y: (zone.y + zone.h / 2) * pixel)
        return Button { choose(zone.slot) } label: {
            Group {
                if isRound { ring(isChosen, pixel) } else { outline(isChosen) }
            }
            .animation(.settle, value: isChosen)
            .frame(width: width, height: height)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .position(middle)
    }

    private func outline(_ isChosen: Bool) -> some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .stroke(Color.accent.opacity(isChosen ? 1 : 0.55), lineWidth: isChosen ? 2.5 : 1.5)
    }

    /// The watch's own ring around its round window takes the accent, or there would be two. It lies on the dark glass,
    /// whatever the face's ground is.
    private func ring(_ isChosen: Bool, _ pixel: CGFloat) -> some View {
        Circle().stroke(Color(0x0B0D0F, 0x0B0D0F), lineWidth: 5.4 * pixel)
            .overlay { Circle().stroke(Color.accent.opacity(isChosen ? 1 : 0.75), lineWidth: (isChosen ? 3.4 : 2) * pixel) }
            .environment(\.colorScheme, .dark)
    }

    /// Its width in pixels of the display, from the middle of one side to the middle of the other.
    private static let ring: CGFloat = 72.8
}

/// Black or white, as the face itself is.
private struct GroundPicker: View {
    var isBlack: Bool
    var set: (Bool) -> Void

    var body: some View {
        HStack(spacing: 6) {
            swatch(true)
            swatch(false)
        }
        .sensoryFeedback(.selection, trigger: isBlack)
    }

    private func swatch(_ black: Bool) -> some View {
        let isChosen: Bool = black == isBlack
        let color: Color = black ? Color(0x0F1215, 0x0F1215) : Color(0xD6DBCD, 0xD6DBCD)
        return Button { set(black) } label: {
            Circle().fill(color)
                .overlay(Circle().strokeBorder(Color.ink3, lineWidth: 1))
                .frame(width: 28, height: 28).padding(4)
                .overlay(Circle().strokeBorder(Color.accent, lineWidth: 2).opacity(isChosen ? 1 : 0))
                .frame(width: 48, height: 44).contentShape(.rect)
                .animation(.settle, value: isChosen)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(black ? "Black" : "White")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
