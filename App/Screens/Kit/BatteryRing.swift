import SwiftUI
import WidgetKit

/// The watch's battery. Also in its widget, where iOS may do the colouring.
struct BatteryRing: View {
    var percent: Int?
    var size: CGFloat = 84

    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        if let percent {
            let isPlain: Bool = mode != .fullColor
            let width: CGFloat = size / 7
            ZStack {
                Circle().stroke(isPlain ? Color.white.opacity(0.2) : Color.raised, lineWidth: width)
                Circle().trim(from: 0, to: Double(percent) / 100)
                    .stroke(isPlain ? Color.white : Color.energy, style: StrokeStyle(lineWidth: width, lineCap: .round))
                    .rotationEffect(.degrees(-90)).widgetAccentable()
                Text("\(percent)%").font(.figure(size * 2 / 7, .semibold)).foregroundStyle(Color.ink)
            }
            .frame(width: size, height: size).padding(size * 0.12)
            .accessibilityElement(children: .ignore).accessibilityLabel("Battery").accessibilityValue("\(percent)%")
        }
    }
}
