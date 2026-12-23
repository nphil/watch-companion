import Observation
import UIKit
import WatchLink

/// The watch as the screens see it.
@MainActor
@Observable
final class LinkModel {
    static let shared = LinkModel()

    private(set) var phase = LinkKeeper.Phase.idle
    private(set) var watchID: UUID?
    private(set) var identity: WatchIdentity?
    private(set) var battery: Int?
    private(set) var sharesNotifications: Bool?
    private(set) var problem: String?
    private(set) var isPicking = false
    let journal = Journal()
    let trial = Trial()

    /// Test switch: how the app answers when the watch asks to get notifications through it.
    var offersNotifications: Bool {
        didSet {
            UserDefaults.standard.set(offersNotifications, forKey: Key.offersNotifications)
            startRadio()
            radio.restart()
        }
    }

    @ObservationIgnored private let radio: WatchRadio
    @ObservationIgnored private var picker: WatchPicker?
    @ObservationIgnored private var isFirstPairing = false

    private enum Key {
        static let watch = "watch"
        static let offersNotifications = "offersNotifications"
    }

    private init() {
        watchID = UserDefaults.standard.string(forKey: Key.watch).flatMap(UUID.init)
        offersNotifications = UserDefaults.standard.bool(forKey: Key.offersNotifications)
        let (reports, inbox) = AsyncStream.makeStream(of: WatchRadio.Report.self)
        let phone = Phone(name: UIDevice.current.name, maker: "Apple", model: UIDevice.current.model,
                          locale: Locale.current.identifier(.icu).split(separator: "@").first.map(String.init) ?? "en_US")
        radio = WatchRadio(phone: phone) { inbox.yield($0) }
        Task { for await report in reports { self.receive(report) } }
    }

    /// Runs at every launch, also when iOS starts the app in the background to hand it the watch.
    func launch(byBluetooth: Bool) {
        let isBackground = UIApplication.shared.applicationState == .background
        journal.note("--- Launched\(isBackground ? " in the background" : "")\(byBluetooth ? " for Bluetooth" : "")")
        trial.launched()
        if watchID != nil { startRadio() }
        let picker = WatchPicker { [weak self] in self?.receive($0) }
        picker.activate()
        self.picker = picker
    }

    // MARK: What the screens ask for

    func choose(_ way: WatchPicker.Way) {
        guard let picker, !isPicking else { return }
        problem = nil
        isPicking = true
        journal.note("Picker opened, \(way == .newPairing ? "new pairing" : "existing pairing")")
        Task {
            do {
                try await picker.show(way)
            } catch {
                problem = "The iPhone could not open its watch picker."
                journal.note("Picker failed: \(error)")
            }
            isPicking = false
        }
    }

    func readBattery() { radio.readBattery() }
    func reconnect() { radio.restart() }
    func askToShareNotifications() { radio.askToShareNotifications() }

    // MARK: What happened

    private func startRadio() {
        guard let watchID else { return }
        var options = WatchConnection.Options()
        options.isFirstPairing = isFirstPairing
        options.sendsNotifications = offersNotifications
        options.isTracing = true
        radio.start(watch: watchID, options)
    }

    private func use(_ watch: UUID, isFirstPairing: Bool) {
        self.isFirstPairing = isFirstPairing
        watchID = watch
        UserDefaults.standard.set(watch.uuidString, forKey: Key.watch)
        startRadio()
    }

    private func receive(_ outcome: WatchPicker.Outcome) {
        switch outcome {
        case .ready(let watch):
            if watchID == nil, let watch { use(watch, isFirstPairing: false) }
        case .chosen(let watch, let way):
            use(watch, isFirstPairing: way == .newPairing)
        case .removed:
            radio.stop()
            (watchID, identity, battery, sharesNotifications) = (nil, nil, nil, nil)
            UserDefaults.standard.removeObject(forKey: Key.watch)
        case .note(let text):
            journal.note(text)
        }
    }

    private func receive(_ report: WatchRadio.Report) {
        switch report {
        case .phase(let phase):
            self.phase = phase
            journal.note("Link: \(phase)")
            trial.link(is: phase)
        case .sharesNotifications(let shares):
            sharesNotifications = shares
            journal.note("Notifications shared by iOS: \(shares)")
        case .note(let text):
            journal.note(text)
        case .event(.identified(let watch)):
            identity = watch
        case .event(.battery(let battery)):
            self.battery = battery.percent
            trial.batteryWasRead()
        case .event(.heard(let message)):
            journal.note("< \(message.kind) \(Self.hex(message.payload))")
        case .event(.said(let message)):
            journal.note("> \(message.kind) \(Self.hex(message.payload))")
        case .event(.failed(let failure)):
            journal.note("Conversation ended: \(failure)")
        case .event(.ready):
            isFirstPairing = false
        case .event(.features), .event(.syncWanted):
            break
        }
    }

    private static func hex(_ bytes: [UInt8]) -> String {
        let shown = bytes.prefix(96).map { String(format: "%02x", $0) }.joined()
        return bytes.count > 96 ? "\(shown)… (\(bytes.count))" : shown
    }
}
