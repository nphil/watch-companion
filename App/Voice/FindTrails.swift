import AppIntents

/// Opens the trail finder, over whatever page is in front.
struct FindTrails: AppIntent {
    static let title: LocalizedStringResource = "Find trails"
    static let supportedModes: IntentModes = .foreground(.immediate)

    @MainActor
    func perform() async throws -> some IntentResult {
        Book.shared.isFindingTrails = true
        return .result()
    }
}
