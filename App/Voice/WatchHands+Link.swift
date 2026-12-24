import Foundation

extension WatchHands {
    /// Runs at every launch, also when iOS starts the app only for one of these.
    static func arm() {
        find = {
            guard await isThere() else { return false }
            return await LinkModel.shared.ringWatch()
        }
        sync = {
            guard await isThere() else { return false }
            return await LinkModel.shared.syncNow()
        }
    }

    /// An app that was just started finds its watch within a few seconds, or it is away.
    private static func isThere() async -> Bool {
        let link = LinkModel.shared
        guard link.watchID != nil else { return false }
        let end = Date.now + 12
        while link.phase != .ready, Date.now < end, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
        return link.phase == .ready
    }
}
