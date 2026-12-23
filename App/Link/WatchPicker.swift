@preconcurrency import AccessorySetupKit
import UIKit

/// Apple's accessory picker. It gives the app exactly one watch, without the general Bluetooth permission.
@MainActor
final class WatchPicker {
    enum Way {
        /// The iPhone is already paired with the watch, for example through another app.
        case existingPairing
        /// The watch shows its pairing screen.
        case newPairing
    }

    enum Outcome {
        case ready(watch: UUID?)
        case chosen(watch: UUID, way: Way)
        case removed
        case note(String)
    }

    private let session = ASAccessorySession()
    private let report: (Outcome) -> Void
    private var way = Way.existingPairing

    init(report: @escaping (Outcome) -> Void) {
        self.report = report
    }

    func activate() {
        session.activate(on: .main) { [weak self] event in
            let kind = event.eventType, watch = event.accessory?.bluetoothIdentifier
            let problem = event.error.map { "\($0)" }
            MainActor.assumeIsolated { self?.receive(kind, watch: watch, problem: problem) }
        }
    }

    func show(_ way: Way) async throws {
        self.way = way
        let descriptor = ASDiscoveryDescriptor()
        descriptor.bluetoothCompanyIdentifier = ASBluetoothCompanyIdentifier(0x0087)
        if way == .newPairing { descriptor.supportedOptions = .bluetoothPairingLE }
        let picture = UIImage(resource: .pickerWatch)
        try await session.showPicker(for: [ASPickerDisplayItem(name: "Instinct 3 Solar", productImage: picture,
                                                              descriptor: descriptor)])
    }

    private func receive(_ kind: ASAccessoryEventType, watch: UUID?, problem: String?) {
        report(.note("Picker event \(kind.rawValue)\(problem.map { ": \($0)" } ?? "")"))
        switch kind {
        case .activated:
            report(.ready(watch: session.accessories.compactMap(\.bluetoothIdentifier).first))
        case .accessoryAdded:
            if let watch { report(.chosen(watch: watch, way: way)) }
        case .accessoryRemoved:
            report(.removed)
        default:
            break
        }
    }
}
