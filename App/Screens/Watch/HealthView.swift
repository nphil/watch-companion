import AppCore
import SwiftUI

/// Apple Health: a switch for each kind of reading.
struct HealthView: View {
    var book: Book
    var health: HealthModel
    @State private var sampleOn = Set(HealthKind.allCases)

    private var refused: Set<HealthKind> {
        book.isSample ? Show.asked.value == nil ? [] : [.sleep] : health.refused
    }

    var body: some View {
        ScrollView {
            Card {
                ForEach(book.isSample ? HealthKind.allCases : health.kinds, id: \.self) { kind in
                    SwitchRow(symbol: kind.symbol, title: health.name(of: kind), note: refused.contains(kind) ? "Not allowed" : nil,
                              isOn: Binding { (book.isSample ? sampleOn : health.on).contains(kind) } set: { isOn in
                                  if !book.isSample { health.set(kind, isOn: isOn) }
                                  else if isOn { sampleOn.insert(kind) } else { sampleOn.remove(kind) }
                              })
                }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle("Apple Health").navigationBarTitleDisplayMode(.inline)
        .task { await health.refresh() }
        .settles("health")
    }
}

private extension HealthKind {
    var symbol: String {
        switch self {
        case .heartRate: "heart"
        case .hrv: "waveform.path.ecg"
        case .sleep: "moon"
        case .steps: "shoeprints.fill"
        case .distance: "ruler"
        case .energy: "flame"
        case .workouts: "figure.run"
        case .bloodOxygen: "drop"
        case .breathing: "wind"
        }
    }
}
