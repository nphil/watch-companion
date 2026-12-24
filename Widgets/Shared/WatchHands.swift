/// What the buttons outside the app do. Only the app has the radio, so it puts its own functions here at launch, and
/// iOS runs both intents in the app, in the background, also when they are pressed in Control Center.
@MainActor
enum WatchHands {
    /// False when no watch answers.
    static var find: (@MainActor () async -> Bool)?
    static var sync: (@MainActor () async -> Bool)?
}
