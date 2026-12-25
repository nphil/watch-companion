import Foundation

extension WatchHands {
    /// Runs at every launch, also when iOS starts the app only for one of these.
    static func arm() {
        find = {
            guard await LinkModel.shared.isThere() else { return false }
            return await LinkModel.shared.ringWatch()
        }
        sync = {
            guard await LinkModel.shared.isThere() else { return false }
            return await LinkModel.shared.syncNow()
        }
    }
}
