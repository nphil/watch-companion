import AppIntents

/// Opens the trail finder with what somebody wants to walk, said in their own words.
struct PlanHike: AppIntent {
    static let title: LocalizedStringResource = "Plan a hike"
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Hike", requestValueDialog: "What kind of hike?")
    var words: String

    static var parameterSummary: some ParameterSummary { Summary("Find \(\.$words)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        Book.shared.planHike(words)
        return .result()
    }
}
