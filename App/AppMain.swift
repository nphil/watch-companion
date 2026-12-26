import SwiftUI
import UserNotifications

@main
struct AppMain: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView(book: .shared, link: .shared, home: .shared)
                .asksBeforePairing(.shared)
        }
        .onChange(of: scenePhase, initial: true) {
            Book.shared.isInFront = $1 != .background
            Standstill.isInFront($1 == .active)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Look.shared.reload()
                LinkModel.shared.wake()
                LinkModel.shared.trial.opened()
                HomeModel.shared.send(.front)
                HealthModel.shared.send()
                Ringer.shared.cameInFront()
                // A watch that is only now connecting syncs by itself.
                if LinkModel.shared.phase == .ready { Task { await LinkModel.shared.syncNow() } }
            }
            LinkModel.shared.journal.note("App is \(phase)")
            // The last moment in which something may appear on the Lock Screen.
            if phase == .inactive { Transfers.shared.leaves() }
            if phase == .background {
                Glances.shared.refresh(isNew: true)
                Logs.shared.leaving()
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Has to be in place before the launch ends.
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
        LinkModel.shared.launch()
        HistoryModel.shared.clearLeftovers()
        // Teaches Siri the names of the faces.
        Phrases.updateAppShortcutParameters()
        return true
    }
}
