import SwiftUI

@main
struct AppMain: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            FirstContactView(link: .shared, trial: LinkModel.shared.trial)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { LinkModel.shared.trial.opened() }
            LinkModel.shared.journal.note("App is \(phase)")
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        LinkModel.shared.launch(byBluetooth: options?[.bluetoothCentrals] != nil)
        return true
    }
}
