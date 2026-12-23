import SwiftUI
import UIKit

/// Finding and connecting the first watch, on one page that changes in place.
struct ConnectView: View {
    var book: Book
    var link: LinkModel
    var done: () -> Void

    @State private var takesLong = false
    @State private var isLooking = false
    @Environment(\.openURL) private var openURL

    private enum Step: Equatable { case start, searching, connecting, connected, bluetoothOff, notAllowed }

    private var step: Step {
        #if DEBUG
        if let value = Show.asked.value, Show.asked.page == "new" {
            return [.start, .searching, .connecting, .connected, .bluetoothOff, .notAllowed][Int(value)]
        }
        #endif
        if link.watchID != nil { return link.phase == .ready ? .connected : link.phase == .radioOff ? .bluetoothOff : .connecting }
        return switch link.search {
        case .idle: .start
        case .running: .searching
        case .bluetoothOff: .bluetoothOff
        case .notAllowed: .notAllowed
        }
    }

    var body: some View {
        let step = step
        VStack(spacing: 0) {
            art(step).frame(maxWidth: .infinity, maxHeight: 400).layoutPriority(-1)
            VStack(spacing: 12) {
                Text(title(step)).font(.head(29, like: .title)).foregroundStyle(Color.ink).titleSize()
                    .contentTransition(.opacity).accessibilityAddTraits(.isHeader)
                if step == .searching, takesLong {
                    VStack(spacing: 6) {
                        Text("Keep it near. Close other watch apps.")
                        Text(link.kind.pairingHint)
                    }
                    .foregroundStyle(Color.ink2)
                    .transition(.opacity)
                }
            }
            .multilineTextAlignment(.center)
            Spacer(minLength: 24)
            buttons(step)
        }
        .padding(.horizontal, 24).padding(.top, 44).padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.ground)
        .overlay(alignment: .top) { corners(step) }
        .animation(.page, value: step).animation(.page, value: takesLong)
        .sensoryFeedback(trigger: step) { $1 == .connected ? .success : nil }
        .settles("new", after: .seconds(1.5))  // the arriving ring takes 1.1 s
        .onChange(of: step) { AccessibilityNotification.Announcement(title($1)).post() }
        .task { if link.watchID == nil, Show.asked.sample == nil { book.prepareSample() } }
        .task(id: step == .searching) {
            takesLong = Show.asked.page == "new"
            guard step == .searching, (try? await Task.sleep(for: .seconds(20))) != nil else { return }
            takesLong = true
        }
    }

    private func title(_ step: Step) -> String {
        switch step {
        case .start: "Connect your watch"
        case .searching: "Searching"
        case .connecting: "Connecting"
        case .connected: "Connected"
        case .bluetoothOff: "Bluetooth is off"
        case .notAllowed: "Bluetooth is off for \(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "")"
        }
    }

    private func art(_ step: Step) -> some View {
        ZStack {
            switch step {
            case .searching, .connecting: Sonar().transition(.opacity)
            case .connected: ArrivalRing().transition(.opacity)
            default: EmptyView()
            }
            if step != .connected { BrandMark(size: 122).transition(.scale(scale: 0.8).combined(with: .opacity)) }
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private func buttons(_ step: Step) -> some View {
        VStack(spacing: 6) {
            switch step {
            case .start: MainButton(title: "Connect") { link.connect() }
            case .searching, .connecting: EmptyView()
            case .connected: MainButton(title: "Done", action: done)
            case .bluetoothOff:
                if link.watchID == nil { MainButton(title: "Try again") { link.connect() } }
            case .notAllowed:
                MainButton(title: "Settings") {
                    if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
                }
            }
            if !book.isSample, link.watchID == nil, [.start, .bluetoothOff, .notAllowed].contains(step) {
                Button("Look around") {
                    isLooking = true
                    Task { await book.lookAround() }
                }
                .font(.body).foregroundStyle(Color.ink2).frame(minHeight: 44).disabled(isLooking)
            }
        }
        .frame(minHeight: 100, alignment: .bottom)
    }

    private func corners(_ step: Step) -> some View {
        HStack {
            if step == .searching || step == .connecting || step == .bluetoothOff && link.watchID != nil {
                Button { link.watchID == nil ? link.stopSearching() : link.removeWatch() } label: {
                    Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.ink)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Cancel")
            }
            Spacer()
            if step != .connected {
                Menu {
                    ShareLink("Share report", item: link.journal.file)
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.ink3)
                        .frame(width: 44, height: 44).contentShape(.circle)
                }
                .accessibilityLabel("More")
            }
        }
        .padding(.horizontal, 16)
    }
}

/// Three quiet rings that leave the mark one after another.
private struct Sonar: View {
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        TimelineView(.animation(paused: isStill)) { time in
            Canvas { context, size in
                let now = time.date.timeIntervalSinceReferenceDate / 2.6
                for i in 0..<3 {
                    let share = isStill ? 0.35 + Double(i) * 0.25 : (now + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    let radius = 61 + share * 89
                    let ring = CGRect(x: size.width / 2 - radius, y: size.height / 2 - radius, width: radius * 2, height: radius * 2)
                    context.stroke(Path(ellipseIn: ring), with: .color(.accent.opacity(0.4 * (1 - share))), lineWidth: 1.5)
                }
            }
        }
        .frame(width: 304, height: 304).accessibilityHidden(true)
    }
}

/// The first day's ring appearing, with a check in it.
private struct ArrivalRing: View {
    @State private var share = 0.0
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        ZStack {
            Spokes(share: share).frame(width: 260, height: 260)
            Image(systemName: "checkmark").font(.system(size: 46, weight: .semibold)).foregroundStyle(Color.ink)
                .opacity(share > 0.5 ? 1 : 0).animation(.settle, value: share > 0.5)
        }
        .onAppear { withAnimation(isStill ? nil : .easeOut(duration: 1.1)) { share = 1 } }
        .accessibilityHidden(true)
    }

    private struct Spokes: View, Animatable {
        var share: Double
        nonisolated var animatableData: Double {
            get { share }
            set { share = newValue }
        }

        var body: some View {
            Canvas { context, size in
                context.translateBy(x: size.width / 2, y: size.height / 2)
                for i in 0..<72 {
                    let grown = min(max(share * 90 - Double(i), 0) / 18, 1)
                    guard grown > 0 else { continue }
                    let angle = Double(i) / 72 * 2 * .pi, length = 14 + 10 * abs(sin(Double(i) * 1.7))
                    var line = Path()
                    line.move(to: CGPoint(x: sin(angle) * 98, y: -cos(angle) * 98))
                    line.addLine(to: CGPoint(x: sin(angle) * (98 + length * grown), y: -cos(angle) * (98 + length * grown)))
                    context.stroke(line, with: .color(i % 3 == 0 ? .stages[2] : .energy),
                                   style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
                }
            }
        }
    }
}
