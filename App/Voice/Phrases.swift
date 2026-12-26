import AppIntents
import Glance

/// What Siri understands without any setup, and what Shortcuts and the Action button offer.
struct Phrases: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: FindWatch(),
            phrases: ["Find my watch with \(.applicationName)", "Find my \(.applicationName) watch"],
            shortTitle: "Find watch", systemImageName: "bell")
        AppShortcut(
            intent: SyncWatch(),
            phrases: ["Sync \(.applicationName)", "Sync my watch with \(.applicationName)"],
            shortTitle: "Sync", systemImageName: "arrow.triangle.2.circlepath")
        AppShortcut(
            intent: AskWatch(),
            phrases: ["\(\.$value) in \(.applicationName)", "What is my \(\.$value) in \(.applicationName)",
                      "Ask \(.applicationName) for my \(\.$value)"],
            shortTitle: "Ask", systemImageName: "bolt")
        AppShortcut(
            intent: GetBriefing(),
            phrases: ["Brief me with \(.applicationName)", "\(.applicationName) briefing", "Good morning \(.applicationName)"],
            shortTitle: "Briefing", systemImageName: "text.quote")
        AppShortcut(
            intent: UseFace(),
            phrases: ["Use \(\.$face) in \(.applicationName)", "Use the \(.applicationName) face \(\.$face)"],
            shortTitle: "Use face", systemImageName: "applewatch.watchface")
        AppShortcut(
            intent: MakeFace(),
            phrases: ["Make a watch face with \(.applicationName)", "Make a watch face in \(.applicationName)",
                      "New watch face in \(.applicationName)"],
            shortTitle: "Make a face", systemImageName: "wand.and.stars")
        AppShortcut(
            intent: FindTrails(),
            phrases: ["Find trails with \(.applicationName)", "Find trails in \(.applicationName)", "Open \(.applicationName) trails"],
            shortTitle: "Find trails", systemImageName: "signpost.right.and.left")
        AppShortcut(
            intent: PlanHike(),
            phrases: ["Plan a hike with \(.applicationName)", "Plan a hike in \(.applicationName)",
                      "Find a hike with \(.applicationName)"],
            shortTitle: "Plan a hike", systemImageName: "figure.hiking")
        AppShortcut(
            intent: PlanWorkout(),
            phrases: ["Plan a workout with \(.applicationName)", "Plan a workout in \(.applicationName)",
                      "New workout in \(.applicationName)"],
            shortTitle: "Plan a workout", systemImageName: "figure.run")
    }
}
