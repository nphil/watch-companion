import AppCore
import HomeLink
import SwiftUI

/// Home Assistant: whether it answers, and what it gets.
struct HomeView: View {
    var book: Book
    var home: HomeModel
    @State private var isTrying = false

    var body: some View {
        let watch = book.watch
        ScrollView {
            VStack(spacing: 0) {
                Card {
                    switch watch.home {
                    case .notSetUp: pairing(home.pairingProblem ?? "Pairing link")
                    case .waiting: Row("house", "Connecting", "")
                    case .connected(let time): Row("checkmark.circle", "Connected", book.words.time(time))
                    case .unreachable(let time):
                        Row(symbol: Image(systemName: "clock"), title: isTrying ? "Connecting" : "Not connected") {
                            if !isTrying { Text("Since \(book.words.time(time))").foregroundStyle(Color.ink2) }
                        }
                        again
                    case .needsAttention(let problem):
                        if problem == .pairAgain || problem == .wrongWatch {
                            pairing(problem.text)
                        } else {
                            Row("exclamationmark.circle", problem.text, "")
                            again
                        }
                    }
                }
                if watch.home != .notSetUp {
                    SectionTitle("Send")
                    Card {
                        ForEach(DataKind.allCases, id: \.self) { kind in
                            Toggle(isOn: Binding { watch.kinds.contains(kind) } set: { book.send(kind, isOn: $0) }) {
                                HStack(spacing: 14) {
                                    Image(systemName: kind.symbol).font(.system(size: 18)).foregroundStyle(Color.ink2).frame(width: 24)
                                    Text(kind.title).foregroundStyle(Color.ink)
                                }
                            }
                            .tint(.accent).padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 60)
                        }
                    }
                    if !book.isSample {
                        Card { Button("Forget", role: .destructive) { home.forget() }
                            .foregroundStyle(Color.bad).frame(maxWidth: .infinity, minHeight: 60).contentShape(.rect) }
                            .padding(.top, 30)
                    }
                }
            }
            .buttonStyle(PressStyle())
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle("Home Assistant").navigationBarTitleDisplayMode(.inline)
    }

    private var again: some View {
        Button {
            guard !book.isSample else { return }
            home.send(.front)
            isTrying = true
            Task {
                try? await Task.sleep(for: .seconds(6))
                isTrying = false
            }
        } label: {
            Text("Try again").foregroundStyle(Color.accent).fontWeight(.semibold)
                .frame(maxWidth: .infinity, minHeight: 60).contentShape(.rect)
        }
        .disabled(isTrying)
    }

    /// iOS asks nothing for its own paste button, which is why there is no field to type in.
    private func pairing(_ title: String) -> some View {
        Row(symbol: Image(systemName: "house"), title: title) {
            PasteButton(payloadType: String.self) { texts in
                Task { @MainActor in if let text = texts.first { home.pair(text) } }
            }
            .buttonBorderShape(.capsule).tint(.accent)
        }
        .accessibilityElement(children: .contain)
    }
}

private extension HomeProblem {
    var text: String {
        switch self {
        case .pairAgain: "Pair again"
        case .confirmInHomeAssistant: "Press Submit there"
        case .update: "Update needed"
        case .wrongWatch: "Other watch paired"
        case .phoneClock: "Check iPhone clock"
        case .appFault: "App error"
        }
    }
}

private extension DataKind {
    var title: String {
        switch self {
        case .heart: "Heart rate, energy, stress"
        case .sleep: "Sleep"
        case .steps: "Steps, floors"
        case .activities: "Activities"
        case .battery: "Battery"
        }
    }

    var symbol: String {
        switch self {
        case .heart: "heart"
        case .sleep: "moon"
        case .steps: "shoeprints.fill"
        case .activities: "figure.run"
        case .battery: "battery.50percent"
        }
    }
}
