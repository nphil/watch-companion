import AppIntents

/// Opens the workouts with what somebody wants to train, said in their own words.
struct PlanWorkout: AppIntent {
    static let title: LocalizedStringResource = "Plan a workout"
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Workout", requestValueDialog: "What do you want to do?")
    var words: String

    static var parameterSummary: some ParameterSummary { Summary("Make \(\.$words)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        Book.shared.planWorkout(words)
        return .result()
    }
}
