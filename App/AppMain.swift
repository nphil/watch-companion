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
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                LinkModel.shared.trial.opened()
                HomeModel.shared.send(.front)
                HealthModel.shared.send()
                Ringer.shared.askIfDue(isInFront: true)
                // A watch that is only now connecting syncs by itself.
                if LinkModel.shared.phase == .ready { Task { await LinkModel.shared.syncNow() } }
            }
            LinkModel.shared.journal.note("App is \(phase)")
            if phase == .background { Logs.shared.leaving() }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Has to be in place before the launch ends.
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
        LinkModel.shared.launch()
        return true
    }
}
