import ActivityKit
import Glance
import ScreenData
import SwiftUI
import WidgetKit

/// A map, an app, a route or a workout on its way to the watch.
struct TransferActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: TransferAttributes.self) { context in
            TransferBanner(transfer: context.attributes.transfer, state: context.state, isStale: context.isStale, words: Words())
                .activityBackgroundTint(Color.ground)
                .widgetURL(context.attributes.transfer.kind.goal.url)
        } dynamicIsland: { context in
            island(context.attributes.transfer, context.state, context.isStale)
        }
    }

    private func island(_ transfer: Transfer, _ state: TransferState, _ isStale: Bool) -> DynamicIsland {
        DynamicIsland {
            DynamicIslandExpandedRegion(.leading) {
                TransferSign(kind: transfer.kind).frame(width: 22, height: 22).foregroundStyle(Color.accent)
                    .padding(.leading, 6).padding(.top, 4)
            }
            DynamicIslandExpandedRegion(.trailing) { TransferEnd(state: state, size: 20).padding(.trailing, 6) }
            DynamicIslandExpandedRegion(.center) {
                Text(transfer.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.ink).lineLimit(1)
            }
            DynamicIslandExpandedRegion(.bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    if state.stage == .moving || state.stage == .waiting { TransferBar(state: state) }
                    Text(state.words(Words(), isStale: isStale)).font(.system(size: 14)).foregroundStyle(Color.ink2)
                }
                .padding(.horizontal, 6).padding(.top, 4)
            }
        } compactLeading: {
            TransferSign(kind: transfer.kind).frame(width: 18, height: 18).foregroundStyle(Color.accent)
        } compactTrailing: {
            TransferRing(state: state)
        } minimal: {
            TransferRing(state: state)
        }
        .widgetURL(transfer.kind.goal.url)
    }
}
