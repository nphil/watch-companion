import WatchLink

/// The made-up watch's side of routes and workouts: it takes a file in a moment, or holds it at a share.
@MainActor
final class SampleSendingLink: SendingLink {
    var heard: (SendEvent) -> Void = { _ in }
    private let isAway: Bool
    private let held: Double?
    private var sends: [String: Task<Void, Never>] = [:]

    init(isAway: Bool, held: Double?) {
        (self.isAway, self.held) = (isAway, held)
    }

    func sendFile(_ file: OutgoingFile) async -> Bool {
        guard !isAway else { return false }
        sends[file.id] = Task { await arrive(file.id) }
        return true
    }

    func cancelFile(id: String) async {
        sends.removeValue(forKey: id)?.cancel()
    }

    private func arrive(_ id: String) async {
        if let held {
            heard(.sending(id: id, held))
            return
        }
        for step in 0...8 {
            heard(.sending(id: id, Double(step) / 8))
            guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return }
        }
        heard(.sent(id: id))
    }
}
