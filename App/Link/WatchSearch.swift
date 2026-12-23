import CoreBluetooth
import Foundation

/// Recognises a watch this app has not met yet.
///
/// iOS holds the link to every watch it is paired with, also when no app talks to it. Such a watch broadcasts nothing
/// and can only be asked for. Any other watch is found by what it broadcasts.
struct WatchSearch {
    struct Find {
        let watch: CBPeripheral
        let kind: WatchKind
        /// The watch is showing its pairing screen.
        let isPairing: Bool
    }

    let kinds: [WatchKind]

    /// A watch the iPhone is connected to.
    func held(by central: CBCentralManager) -> Find? {
        for kind in kinds {
            let own = central.retrieveConnectedPeripherals(withServices: kind.channels.map { CBUUID(string: $0.service) })
            // iOS lists a watch only under services it has seen itself; the common ones need the name as well.
            let named = (own + central.retrieveConnectedPeripherals(withServices: kind.commonServices.map { CBUUID(string: $0) }))
                .first { watch in kind.entries.contains { watch.name?.hasPrefix($0.name) ?? false } }
            if let watch = named ?? own.first { return Find(watch: watch, kind: kind, isPairing: false) }
        }
        return nil
    }

    func recognise(_ watch: CBPeripheral, _ broadcast: [String: Any]) -> Find? {
        guard let data = broadcast[CBAdvertisementDataManufacturerDataKey] as? Data,
              let kind = kinds.first(where: { $0.entries.contains { data.starts(with: $0.broadcast) } }) else { return nil }
        return Find(watch: watch, kind: kind, isPairing: broadcast[CBAdvertisementDataLocalNameKey] != nil)
    }
}
