import Faces
import SwiftUI

/// What can stand in one place of a face, each with what it says now. It stays open: the picture above changes at once.
struct FaceValuesSheet: View {
    var book: Book
    var design: FaceDesign
    var slot: FaceDesign.Slot

    @State private var readings: [String: String] = [:]

    var body: some View {
        let order: FaceOrder = book.faces.order(design, minute: book.now)
        let chosen: String? = book.faces.choices(for: design).slots[slot.id]
        ScrollViewReader { reader in
            ScrollView { content(chosen) }
                // The picture of the values of the home shows the end of the list.
                .defaultScrollAnchor(Show.asked.page == "facehome" ? .bottom : nil)
                .onAppear {
                    if let chosen, Show.asked.page != "facehome" { reader.scrollTo(chosen, anchor: .center) }
                }
        }
        .background(Color.ground)
        .task { await book.readHomeValues() }
        .task(id: order.data) {
            let words: [String] = Array(Set(design.slots.flatMap(\.values)))
            readings = await book.faces.painter.readings(words, order)
        }
    }

    private func content(_ chosen: String?) -> some View {
        let words: [String] = words(chosen)
        return VStack(spacing: 0) {
            Text(slot.name).font(.head(20)).foregroundStyle(Color.ink).titleSize()
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
            ForEach(FaceValue.grouped(words), id: \.name) { group in
                title(group.name)
                list(group.words, chosen)
            }
            if slot.takesHome, book.watch.home != .notSetUp { homeList(chosen) }
            if words.contains("none") { list(["none"], chosen).padding(.top, 24) }
        }
        .padding(.horizontal, 16).padding(.top, 26).padding(.bottom, 24)
        .buttonStyle(PressStyle())
        .sensoryFeedback(.selection, trigger: chosen)
    }

    /// Quieter than a `SectionTitle`: the sheet's own title is that large.
    private func title(_ group: String) -> some View {
        Text(group).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Color.ink2)
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
            .padding(.leading, 16).padding(.top, 22).padding(.bottom, 8)
    }

    private func list(_ words: [String], _ chosen: String?) -> some View {
        Card(inset: 16) {
            ForEach(words, id: \.self) { word in
                row(word, FaceValue.title(word) ?? "", reading: readings[word], isChosen: word == chosen)
            }
        }
    }

    /// The values marked in Home Assistant, each with what it says now.
    @ViewBuilder
    private func homeList(_ chosen: String?) -> some View {
        if let values: [FaceHome] = book.faces.home {
            title("Home Assistant")
            Card(inset: 16) {
                ForEach(values) { value in
                    let word: String = FaceValue.home(value.id)
                    row(word, value.name, reading: value.shown, isChosen: word == chosen)
                }
                if values.isEmpty { chooseThere }
            }
        } else if book.faces.isHomeSilent {
            title("Home Assistant")
            Card(inset: 16) {
                Text("No answer").foregroundStyle(Color.ink2)
                    .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading).padding(.horizontal, 16)
            }
        }
    }

    private var chooseThere: some View {
        Button { book.chooseHomeValues() } label: {
            HStack(spacing: 12) {
                Text("Choose in Home Assistant").foregroundStyle(Color.accent)
                Spacer(minLength: 0)
                Chevron()
            }
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60).contentShape(.rect)
        }
    }

    /// The next event only where the iPhone may read the calendar, or can still ask for it.
    private func words(_ chosen: String?) -> [String] {
        FaceShelf.values(of: slot).filter { $0 != "event" || $0 == chosen || !book.isCalendarRefused }
    }

    private func row(_ word: String, _ title: String, reading: String?, isChosen: Bool) -> some View {
        Button { choose(word) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Color.ink)
                    if let reading, !reading.isEmpty {
                        Text(reading).font(.subheadline).monospacedDigit().foregroundStyle(Color.ink2)
                    }
                }
                Spacer(minLength: 0)
                if isChosen {
                    Image(systemName: "checkmark").font(.system(.body, weight: .semibold)).foregroundStyle(Color.accent)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 60).contentShape(.rect)
        }
        .id(word)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func choose(_ word: String) {
        if word == "event", !book.hasCalendar { book.setCalendar(true) }
        book.faces.set(word, in: slot.id, of: design.id)
    }
}
