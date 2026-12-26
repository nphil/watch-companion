import SwiftUI

/// Something in somebody's own words. Return ends it and is no new line.
struct WordsField: View {
    var example: String
    /// For VoiceOver, which the example would tell nothing.
    var label: String
    @Binding var text: String
    var done: () -> Void = {}

    @FocusState private var isWriting: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            TextField(label, text: $text, prompt: Text(example).foregroundStyle(Color.ink2), axis: .vertical)
                .lineLimit(1...4).focused($isWriting).submitLabel(.done)
                .padding(.leading, 16).padding(.vertical, 14)
                .accessibilityLabel(label)
            Button("Clear", systemImage: "xmark.circle.fill") { text = "" }
                .labelStyle(.iconOnly).foregroundStyle(Color.ink3)
                .frame(width: 44, height: 50).contentShape(.rect)
                .opacity(text.isEmpty ? 0 : 1).disabled(text.isEmpty).accessibilityHidden(text.isEmpty)
        }
        .background(Color.panel, in: .rect(cornerRadius: 20, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.edge) }
        .buttonStyle(PressStyle())
        .onChange(of: text) { _, words in
            guard words.contains("\n") else { return }
            text = words.replacing("\n", with: "")
            isWriting = false
            done()
        }
    }
}
