import AppCore
import SwiftUI

// What the pages of routes and workouts share.

/// A name that is changed by typing into it. It is kept when the typing is done or the page is left.
struct NameField: View {
    var current: String
    var rename: (String) -> Void
    /// Where an emptied name means something else than leaving it, like bringing back the watch's own.
    var clear: (() -> Void)?
    @State private var name = ""
    @FocusState private var isNaming: Bool

    var body: some View {
        TextField("Name", text: $name)
            .font(.head(27, like: .title)).tracking(-0.5).foregroundStyle(Color.ink).titleSize()
            .multilineTextAlignment(.center).submitLabel(.done).focused($isNaming)
            .accessibilityLabel("Name")
            .onChange(of: current, initial: true) { name = current }
            .onChange(of: isNaming) { if !isNaming { keep() } }
            .onDisappear { keep() }
    }

    private func keep() {
        if name.trimmingCharacters(in: .whitespaces).isEmpty {
            name = current
            clear?()
        } else if name != current {
            rename(name)
        }
    }
}

/// One number of a page with its name under it.
struct NamedFigure: View {
    var value: String
    var name: String

    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.head(24, like: .title2)).foregroundStyle(Color.ink).tracking(-0.3)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(name).font(.subheadline).foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

/// The one button that puts it on the watch.
struct SendButton<Item: Shelved>: View {
    var model: ShelfModel<Item>
    var id: String
    var isConnected: Bool

    var body: some View {
        if let item = model.item(id) {
            let waiting: String? = isConnected ? nil : "Sends when connected"
            GetButton(phase: phase(item), waiting: waiting, get: { model.send(id) }, stop: { model.stop(id) })
        }
    }

    private func phase(_ item: Item) -> GetPhase {
        if let share: Double = model.progress[id] { return .moving(share) }
        if item.isWanted { return .waiting }
        if let failure: ShelfFailure = item.failure { return .failed(failure.words) }
        return model.isOnWatch(item) ? .done("On watch") : .ask("Send to watch")
    }
}

/// In the menu of a page once the watch has it.
struct SendAgain<Item: Shelved>: View {
    var model: ShelfModel<Item>
    var id: String

    var body: some View {
        if let item = model.item(id), model.isOnWatch(item), !item.isWanted {
            Button("Send again", systemImage: "arrow.clockwise") { model.send(id) }
        }
    }
}
