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
        ScrollView {
            VStack(spacing: 14) {
                Text(slot.name).font(.head(20)).foregroundStyle(Color.ink).titleSize()
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                list(order.choices.slots[slot.id])
            }
            .padding(.horizontal, 16).padding(.top, 26).padding(.bottom, 24)
        }
        .background(Color.ground)
        .task(id: order.data) {
            let words: [String] = Array(Set(design.slots.flatMap(\.values)))
            readings = await book.faces.painter.readings(words, order)
        }
    }

    private func list(_ chosen: String?) -> some View {
        Card(inset: 16) {
            ForEach(words(chosen), id: \.self) { word in row(word, isChosen: word == chosen) }
        }
        .buttonStyle(PressStyle())
        .sensoryFeedback(.selection, trigger: chosen)
    }

    /// The next event only where the iPhone may read the calendar, or can still ask for it.
    private func words(_ chosen: String?) -> [String] {
        FaceShelf.values(of: slot).filter { $0 != "event" || $0 == chosen || !book.isCalendarRefused }
    }

    private func row(_ word: String, isChosen: Bool) -> some View {
        Button { choose(word) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(FaceValue.title(word) ?? "").foregroundStyle(Color.ink)
                    if let reading: String = readings[word], !reading.isEmpty {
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
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func choose(_ word: String) {
        if word == "event", !book.hasCalendar { book.setCalendar(true) }
        book.faces.set(word, in: slot.id, of: design.id)
    }
}
