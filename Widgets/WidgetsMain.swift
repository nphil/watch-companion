import SwiftUI
import WidgetKit

@main
struct WidgetsMain: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        SleepWidget()
        WatchWidget()
        EnergyWidget()
        HeartWidget()
        FindControl()
        SyncControl()
        TransferActivity()
    }
}
