import AppIntents

/// Opens the watch faces with those that fit what somebody said.
struct MakeFace: AppIntent {
    static let title: LocalizedStringResource = "Make a watch face"
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Watch face", requestValueDialog: "What should be on it?")
    var words: String

    static var parameterSummary: some ParameterSummary { Summary("Make a face with \(\.$words)") }

    @MainActor
    func perform() async throws -> some IntentResult {
        Book.shared.makeFace(words)
        return .result()
    }
}
