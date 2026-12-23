import ScreenData
import SwiftUI

/// The battery from the last charge to the day it runs out.
struct BatteryView: View {
    var page: BatteryPage
    /// What the watch said last.
    var percent: Int?
    var words: Words
    var today: Int
    @State private var held: Double?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    PageTitle(title)
                    Text(line).foregroundStyle(Color.ink2).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
                .padding(.horizontal, 16).padding(.top, 4)
                chart.frame(height: 214).padding(.top, 16)
                HStack {
                    Text("Charged \(words.date(Clock.day(of: page.charged)))")
                    Spacer()
                    if !page.light.isEmpty {
                        RoundedRectangle(cornerRadius: 3).fill(Color.sun).frame(width: 14, height: 9)
                        Text("Solar")
                        Spacer()
                    }
                    Text("Empty \(words.date(Clock.day(of: page.empty)))")
                }
                .font(.footnote).foregroundStyle(Color.ink3).fixedPlaceSize()
                .padding(.horizontal, 16).padding(.top, 14)
                Card { Row("battery.75percent", "Daily use", "\(words.number(page.dailyUse, places: 1))%") }
                    .padding(.horizontal, 16).padding(.top, 22)
            }
            .padding(.bottom, 24)
        }
        .fadesUnderBar()
        .background(Color.ground)
        .navigationTitle("Battery").navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: held.map { Clock.day(of: $0) })
        .settles("battery")
    }

    private var title: String {
        if let held { return words.day(Clock.day(of: held), today: today) }
        return page.daysLeft == 1 ? "1 day left" : "\(page.daysLeft) days left"
    }

    private var line: String { "\(held.map { Int(level(at: $0).rounded()) } ?? percent ?? Int(page.now.percent.rounded()))%" }

    private func level(at minute: Double) -> Double {
        guard minute < page.now.minute else {
            return page.now.percent * max(page.empty - minute, 0) / max(page.empty - page.now.minute, 1)
        }
        let i = max((page.levels.firstIndex { $0.minute >= minute } ?? 1), 1)
        guard page.levels.indices.contains(i) else { return page.now.percent }
        let a = page.levels[i - 1], b = page.levels[i]
        let share = min(max((minute - a.minute) / max(b.minute - a.minute, 1), 0), 1)
        return a.percent + (b.percent - a.percent) * share
    }

    private var chart: some View {
        GeometryReader { space in
            let width = space.size.width, start = page.levels[0].minute, whole = max(page.empty - start, 1)
            let x = { (minute: Double) in (minute - start) / whole * width }
            let y = { (percent: Double) in 172 - percent / 100 * 164 }
            Canvas { context, _ in
                var line = Path()
                line.addLines(page.levels.map { CGPoint(x: x($0.minute), y: y($0.percent)) })
                var fill = line
                fill.addLine(to: CGPoint(x: x(page.now.minute), y: 172))
                fill.addLine(to: CGPoint(x: 0, y: 172))
                fill.closeSubpath()
                context.fill(fill, with: .linearGradient(Gradient(colors: [.energyFill, .energyFill.opacity(0.35)]),
                                                         startPoint: .zero, endPoint: CGPoint(x: 0, y: 172)))
                context.stroke(line, with: .color(.energy), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                var rest = Path()
                rest.move(to: CGPoint(x: x(page.now.minute), y: y(page.now.percent)))
                rest.addLine(to: CGPoint(x: width, y: y(0)))
                context.stroke(rest, with: .color(.ink3), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 6]))
                let first = Double(Clock.day(of: start)) * 1440, day = 1440 / whole * width
                for (i, light) in page.light.enumerated() {
                    let height = max(light * 34, 3)
                    let bar = CGRect(x: x(first + Double(i) * 1440) + day * 0.13, y: 212 - height, width: day * 0.74, height: height)
                    context.fill(Path(roundedRect: bar, cornerRadius: min(2.5, height / 2)), with: .color(.sun))
                }
                let mark = held ?? page.now.minute, at = CGPoint(x: x(mark), y: y(level(at: mark)))
                context.fill(Path(CGRect(x: at.x - 1, y: 0, width: 2, height: 178)), with: .color(.ink))
                context.fill(Path(ellipseIn: CGRect(x: at.x - 8, y: at.y - 8, width: 16, height: 16)), with: .color(.ground))
                context.fill(Path(ellipseIn: CGRect(x: at.x - 5, y: at.y - 5, width: 10, height: 10)), with: .color(.energy))
            }
            .contentShape(.rect)
            .gesture(Scrub(move: { held = start + min(max(Double($0.x / width), 0), 1) * whole }, end: { held = nil }))
        }
        .accessibilityHidden(true)
    }
}
