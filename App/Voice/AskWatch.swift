import AppIntents
import Glance
import ScreenData

/// `AskedValue` for Siri: iOS reads its cases while the app is built, so they stand here.
enum Asked: String, AppEnum {
    case energy, heart, steps, sleep, battery

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Value"
    static let caseDisplayRepresentations: [Asked: DisplayRepresentation] = [
        .energy: "Energy",
        .heart: "Heart rate",
        .steps: "Steps",
        .sleep: "Sleep",
        .battery: "Watch battery",
    ]
}

struct NothingRead: Error, CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource { "No reading yet" }
}

/// Says what is worth knowing now: in the morning the whole sentence, later what matters next.
struct GetBriefing: AppIntent {
    static let title: LocalizedStringResource = "Get briefing"
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let briefing = await Briefing.now()
        guard let text = briefing?.sentence ?? briefing?.line else { throw NothingRead() }
        return .result(value: text, dialog: "\(text)")
    }
}

/// Says one value of the watch, and hands its number on to a shortcut.
struct AskWatch: AppIntent {
    static let title: LocalizedStringResource = "Get value"
    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Value")
    var value: Asked

    static var parameterSummary: some ParameterSummary { Summary("Get \(\.$value)") }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let glance = await Glances.shared.newest()
        guard let asked = AskedValue(rawValue: value.rawValue),
              let answer = glance?.answer(asked, now: Glances.now, Words()) else { throw NothingRead() }
        return .result(value: answer.value, dialog: "\(answer.text)")
    }
}
