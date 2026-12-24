import AppIntents

struct WatchAway: Error, CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource { "Watch not connected" }
}

struct FindWatch: AppIntent {
    static let title: LocalizedStringResource = "Find watch"
    static let allowedExecutionTargets: IntentExecutionTargets = .main
    static let supportedModes: IntentModes = .background

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard await WatchHands.find?() == true else { throw WatchAway() }
        return .result(dialog: "Your watch is ringing.")
    }
}

struct SyncWatch: AppIntent {
    static let title: LocalizedStringResource = "Sync"
    static let allowedExecutionTargets: IntentExecutionTargets = .main
    static let supportedModes: IntentModes = .background

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard await WatchHands.sync?() == true else { throw WatchAway() }
        return .result(dialog: "Syncing.")
    }
}
