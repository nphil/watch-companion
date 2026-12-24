import AppIntents
import SwiftUI
import WidgetKit

/// For Control Center, the Lock Screen and the Action button. Both run in the app without opening it.
struct FindControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "find") {
            ControlWidgetButton(action: FindWatch()) { Label("Find watch", systemImage: "bell") }
        }
        .displayName("Find watch")
    }
}

struct SyncControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "sync") {
            ControlWidgetButton(action: SyncWatch()) { Label("Sync", systemImage: "arrow.triangle.2.circlepath") }
        }
        .displayName("Sync")
    }
}
