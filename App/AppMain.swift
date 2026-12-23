import SwiftUI
import UserNotifications

@main
struct AppMain: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            FirstContactView(link: .shared, trial: LinkModel.shared.trial, home: .shared)
                .asksBeforePairing(.shared)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                LinkModel.shared.trial.opened()
                HomeModel.shared.send(.front)
            }
            LinkModel.shared.journal.note("App is \(phase)")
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
