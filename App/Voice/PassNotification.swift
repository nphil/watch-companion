import AppCore
import AppIntents

/// What the person's automation "When I receive a notification from ..." calls with each one; `NoticesModel` decides about
/// it. The ready-made shortcut (`tools/make_shortcut.py`) names this action and its parameters, so they keep their names.
struct PassNotification: AppIntent {
    static let title: LocalizedStringResource = "Show on watch"
    static let description = IntentDescription("Shows a notification on the watch, if it is one that matters.")
    static let supportedModes: IntentModes = .background
    /// It runs while the iPhone is locked: that is when the watch is of use.
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "App") var app: String?
    @Parameter(title: "App name") var appName: String?
    @Parameter(title: "Title") var title: String?
    @Parameter(title: "Subtitle") var subtitle: String?
    @Parameter(title: "Text") var text: String?
    @Parameter(title: "Sender") var sender: String?
    @Parameter(title: "Time sensitive") var isUrgent: Bool?

    static var parameterSummary: some ParameterSummary {
        Summary("Show \(\.$title) on watch") {
            \.$app
            \.$appName
            \.$subtitle
            \.$text
            \.$sender
            \.$isUrgent
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        await LinkModel.shared.notices.take(PhoneNotice(
            app: app ?? appName ?? "", appName: appName, title: title ?? "", subtitle: subtitle ?? "", text: text ?? "",
            sender: sender, isUrgent: isUrgent ?? false, time: .now))
        return .result()
    }
}
