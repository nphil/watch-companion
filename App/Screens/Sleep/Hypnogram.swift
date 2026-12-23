import ScreenData
import SwiftUI

/// A night in four lanes: awake, REM, light and deep, joined by thin lines.
struct Hypnogram: View {
    var night: NightOfDay.Slept

    nonisolated static func lane(_ stage: SleepStage) -> Double {
        switch stage {
        case .awake: 0
        case .dreaming: 1
        case .light: 2
        case .deep: 3
        }
    }

    var body: some View {
        Canvas { context, size in
            let lane = size.height / 4, thick = max(7, 0.62 * lane), whole = max(night.end - night.start, 1)
            func x(_ minute: Double) -> Double { (minute - night.start) / whole * size.width }
            func y(_ stage: SleepStage) -> Double { (Self.lane(stage) + 0.5) * lane }
            var links = Path()
            for (one, next) in zip(night.stages, night.stages.dropFirst()) {
                links.move(to: CGPoint(x: x(next.start), y: y(one.kind)))
                links.addLine(to: CGPoint(x: x(next.start), y: y(next.kind)))
            }
            context.stroke(links, with: .color(.ink3.opacity(0.45)), lineWidth: 1)
            for part in night.stages {
                let width = max(x(part.end) - x(part.start), 3)
                let bar = CGRect(x: x(part.start), y: y(part.kind) - thick / 2, width: width, height: thick)
                context.fill(Path(roundedRect: bar, cornerRadius: min(4, width / 2)), with: .color(part.kind.color))
            }
        }
        .accessibilityHidden(true)
    }
}
