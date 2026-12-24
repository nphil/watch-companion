import AppCore
import Faces
import Foundation
import HomeLink
import Observation
import UIKit
import UserNotifications

/// Home Assistant as the screens see it.
@MainActor
@Observable
final class HomeModel {
    static let shared = HomeModel()

    struct Offer {
        let link, address: String
    }

    private(set) var state = HomeState.notSetUp
    /// What is sent there.
    private(set) var kinds = Set(DataKind.allCases)
    /// Why the last link was not taken, in a few words.
    private(set) var pairingProblem: String?
    /// A pairing link that was opened, waiting for the person's yes.
    private(set) var offer: Offer?
    var isOffered: Bool {
        get { offer != nil }
        set { if !newValue { offer = nil } }
    }

    @ObservationIgnored private let service = HomeService(secrets: Keychain(), settings: Settings(), hands: PhoneHands())

    private init() {
        Task { await refresh() }
    }

    /// Takes an opened `librewatch://pair?…` link as an offer.
    func consider(_ link: String) {
        guard let pairing = try? Pairing(link: link) else { return pair(link) }  // says what is wrong with it
        offer = Offer(link: link, address: (pairing.externalAddress ?? pairing.internalAddress)?.host() ?? "")
    }

    /// Takes a pasted link, or an offer the person agreed to.
    func pair(_ link: String) {
        Task {
            do {
                try await service.pair(link: link)
                pairingProblem = nil
            } catch {
                pairingProblem = switch error as? Pairing.LinkError {
                case .notAPairingLink: "Not a link"
                case .unsupportedVersion: "Update needed"
                case nil: "Could not save"
                }
                return LinkModel.shared.journal.note("Home Assistant: pairing failed", .problem)
            }
            await refresh()
            await withBackgroundTime("home") { [service] in
                if let source = await LinkModel.shared.homeSource() { await service.greet(source) }
            }
            await refresh()
            // Its messages reach the watch as notifications. Last, because iOS may just have asked for the local network.
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        }
    }

    func forget() {
        Task {
            do {
                try await service.forget()
            } catch {
                pairingProblem = "Could not forget"
            }
            await refresh()
        }
    }

    func set(_ kind: DataKind, isOn: Bool) {
        Task {
            await service.set(kind, isOn: isOn)
            await refresh()
            send(.front)
        }
    }

    /// Sends what is new, in iOS background time where the app is not in front.
    func send(_ reason: SendReason) {
        Task {
            await withBackgroundTime("home") { [service] in
                guard await service.snapshot.state != .notSetUp,
                      let source = await LinkModel.shared.homeSource() else { return }
                await service.send(reason, from: source)
            }
            await refresh()
        }
    }

    /// The marked values of the home, for the watch face and its pictures. Nil when not paired, or while Home Assistant
    /// does not answer. Their names and readings never go into the journal.
    func faceValues() async -> [FaceHome]? {
        guard let source = await LinkModel.shared.homeSource() else { return nil }
        return await service.values(from: source)?.map { FaceHome(id: $0.id, name: $0.name, text: $0.text) }
    }

    /// LibreWatch's page in Home Assistant: in its app, else in the browser.
    func openIntegration() async {
        let page = "config/integrations/integration/librewatch"
        if let link = URL(string: "homeassistant://navigate/\(page)"), await UIApplication.shared.open(link) { return }
        if let web = await service.webAddress { await UIApplication.shared.open(web.appending(path: page)) }
    }

    private func refresh() async {
        let now = await service.snapshot
        if now.state != state {
            let isStuck = if case .needsAttention = now.state { true } else { false }
            LinkModel.shared.journal.note("Home Assistant: \(now.state)", isStuck ? .problem : .normal)
        }
        (state, kinds) = (now.state, now.kinds)
    }
}
