import Faces
import SwiftUI

/// All faces in their groups, each as the watch would show it now.
struct FacesView: View {
    var book: Book
    var zoom: Namespace.ID

    @Environment(\.displayScale) private var scale
    @State private var drawn: Set<String> = []

    var body: some View {
        ScrollView { groups }
            .fadesUnderBar()
            .background(Color.ground)
            .navigationTitle("Faces").navigationBarTitleDisplayMode(.inline)
            .modifier(FeedsFaces(book: book))
            .settles("faces", when: drawn.count >= 5)
    }

    private var groups: some View {
        let groups: [(name: String, designs: [FaceDesign])] = book.faces.groups
        return VStack(spacing: 0) {
            ForEach(groups, id: \.name) { group in
                SectionTitle(group.name)
                grid(group.designs)
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 24)
    }

    private func grid(_ designs: [FaceDesign]) -> some View {
        let columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 12), count: 2)
        return LazyVGrid(columns: columns, spacing: 24) {
            ForEach(designs) { design in cell(design) }
        }
    }

    private func cell(_ design: FaceDesign) -> some View {
        NavigationLink(value: WatchView.Page.face(design.id)) {
            VStack(spacing: 10) {
                LiveFace(book: book, design: design, part: .disc, glass: WatchPart.disc.display(within: 172, scale)) { _ in
                    drawn.insert(design.id)
                }
                    .matchedTransitionSource(id: design.id, in: zoom)
                VStack(spacing: 2) {
                    Text(design.name).font(.system(.body, weight: .semibold)).foregroundStyle(Color.ink)
                    FaceMark(book: book, design: design)
                }
            }
            .frame(maxWidth: .infinity).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityElement(children: .combine)
    }
}

/// Whether a design is on the watch, or chosen and on its way. Its line stays free where neither is so.
private struct FaceMark: View {
    var book: Book
    var design: FaceDesign

    var body: some View {
        let isShown: Bool = book.faces.shown(book.faceApp)?.id == design.id
        let isChosen: Bool = book.faces.status.chosen == design.id
        ZStack {
            Text(" ").accessibilityHidden(true)
            if isShown {
                Label("On watch", systemImage: "checkmark").foregroundStyle(Color.energy)
            } else if isChosen {
                let isSending: Bool = book.faces.isSending
                Label(isSending ? "Sending" : "Waiting", systemImage: isSending ? "arrow.up" : "clock").foregroundStyle(Color.sun)
            }
        }
        .font(.system(.footnote, weight: .semibold)).labelStyle(CloseLabel())
    }
}

private struct CloseLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.icon; configuration.title }
    }
}
