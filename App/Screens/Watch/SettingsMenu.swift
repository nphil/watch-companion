import SwiftUI
import WatchLink

// What the watch offers for a whole page, in its words: pages behind buttons of the navigation bar, and what takes the
// page's activity away in red rows at its end.

extension SettingsPage {
    var links: [SettingsMenuItem] { (menu ?? []).filter { if case .open = $0.does { true } else { false } } }
    var actions: [SettingsMenuItem] { (menu ?? []).filter { if case .act = $0.does { true } else { false } } }
}

struct SettingsBar: ViewModifier {
    var items: [SettingsMenuItem]
    var open: (SettingsAddress, String) -> Void

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                ForEach(items.indices, id: \.self) { index in button(items[index]) }
            }
        }
    }

    @ViewBuilder
    private func button(_ item: SettingsMenuItem) -> some View {
        if case .open(let address) = item.does {
            Button(item.title) { open(address, item.title) }
        }
    }
}

/// A row that takes away: it asks first, with the watch's words when it has them.
struct SettingsRemoval: View {
    var book: Book
    var page: Int
    var item: SettingsMenuItem
    @Binding var answer: String?

    @State private var isAsking = false

    var body: some View {
        var opacity: Double = 1
        if !book.watch.isConnected { opacity = 0.5 }
        return Button { tap() } label: {
            SettingsLine(row: SettingsRow(id: item.id, title: item.title), tint: Color.bad)
        }
        .buttonStyle(PressStyle())
        .opacity(opacity)
        .alert(question, isPresented: $isAsking) { buttons } message: { words }
    }

    private func tap() {
        if book.watch.isConnected { isAsking = true } else { answer = "Watch not connected" }
    }

    private var confirmation: SettingsConfirmation? {
        if case .act(let words) = item.does { words } else { nil }
    }

    private var question: String {
        if let title: String = confirmation?.title { return title }
        return item.title
    }

    @ViewBuilder
    private var buttons: some View {
        let yes: String = confirmation?.yes ?? item.title
        Button(yes, role: .destructive) { book.settings.change(page: page, row: item.id, to: .menu) }
        let no: String = confirmation?.no ?? "Cancel"
        Button(no, role: .cancel) {}
    }

    @ViewBuilder
    private var words: some View {
        if let text: String = confirmation?.text { Text(text) }
    }
}
