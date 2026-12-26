import Faces
import SwiftUI

/// All faces in their groups, each as the watch would show it now. While somebody writes what theirs should be like, the
/// ones that fit stand there instead, filled in that way.
struct FacesView: View {
    var book: Book
    var zoom: Namespace.ID
    var open: (String) -> Void

    @Environment(\.displayScale) private var scale
    @State private var drawn: Set<String> = []

    var body: some View {
        @Bindable var book: Book = book
        let wished: [WishedFace] = book.faces.faces(for: book.faceWords)
        ScrollView {
            VStack(spacing: 0) {
                WordsField(example: "Mountains, heart rate, sunset, white", label: "Watch face in your own words",
                           text: $book.faceWords)
                if wished.isEmpty { groups } else { grid(wished.map(\.design), wished).padding(.top, 24) }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 24)
            .animation(.settle, value: wished.map(\.id))
        }
            .scrollDismissesKeyboard(.interactively)
            .fadesUnderBar()
            .background { Ground() }
            .navigationTitle("Faces").navigationBarTitleDisplayMode(.inline)
            .modifier(FeedsFaces(book: book))
            .settles("faces", "facewords", "facewordsmany", when: drawn.count >= (wished.isEmpty ? 5 : wished.count))
    }

    private var groups: some View {
        let groups: [(name: String, designs: [FaceDesign])] = book.faces.groups
        return VStack(spacing: 0) {
            ForEach(groups, id: \.name) { group in
                SectionTitle(group.name)
                grid(group.designs)
            }
        }
    }

    private func grid(_ designs: [FaceDesign], _ wished: [WishedFace] = []) -> some View {
        let columns: [GridItem] = Array(repeating: GridItem(.flexible(), spacing: 12), count: 2)
        return LazyVGrid(columns: columns, spacing: 24) {
            ForEach(designs) { design in cell(design, wished.first { $0.id == design.id }) }
        }
    }

    private func cell(_ design: FaceDesign, _ wished: WishedFace?) -> some View {
        Button {
            if let wished { book.take(wished) }
            open(design.id)
        } label: {
            VStack(spacing: 10) {
                LiveFace(book: book, design: design, part: .disc, glass: WatchPart.disc.display(within: 172, scale),
                         wished: wished) { _ in
                    drawn.insert(design.id)
                }
                    .matchedTransitionSource(id: design.id, in: zoom)
                VStack(spacing: 2) {
                    Text(design.name).font(.system(.body, weight: .semibold)).foregroundStyle(Color.ink)
                    if let wished, !wished.missing.isEmpty {
                        Text("No \(wished.missing.joined(separator: ", "))").font(.footnote).foregroundStyle(Color.ink2)
                            .multilineTextAlignment(.center)
                    } else if wished == nil || wished?.choices == book.faces.choices(for: design) {
                        // The watch may show the same design filled in otherwise.
                        FaceMark(book: book, design: design)
                    }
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
