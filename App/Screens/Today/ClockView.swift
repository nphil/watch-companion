import ScreenData
import SwiftUI

/// The clock of Today: a real one, with the last hours around it, each at its place. While a finger turns it, the hands fold
/// into the middle, which opens and tells the time in figures; at rest they swing out again, to the moment chosen.
struct ClockView: View {
    @Bindable var model: TodayModel
    var size: Double
    var words: Words
    /// Now, on the watch's clock.
    var now: Double
    /// Its seconds run: it is this moment, not a made-up one.
    var isRunning: Bool
    /// Said while nothing more is known, like "Syncing".
    var news: String?
    /// Held for half a second.
    var held: () -> Void

    @State private var grown = 1.0
    @State private var fold = 0.0
    /// 1: the clock tells the time, as every clock does. 0: it shows what is in hand, from the newest reading on.
    @State private var lead = 1.0
    @State private var finger: Finger?
    /// Held long enough to open the look: the rest of this touch does nothing.
    @State private var isSpent = false
    /// False again also when the system takes the finger away, which ends no drag.
    @GestureState private var isTouched = false
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.colorScheme) private var scheme

    private struct Pose: Equatable {
        var isTurning: Bool
        var tellsTime: Bool
    }

    private struct Finger {
        var angle: Double
        var hasTurned = false
        /// The turns of the last moments, for the speed at the end.
        var turns: [(time: Date, minutes: Double)] = []
    }

    private var face: ClockFace { ClockFace(rawValue: Look.shared.choice.clock) ?? .atelier }

    var body: some View {
        let time = model.time, face = face, theme = Look.shared.theme(scheme)
        // What is not read yet stays empty.
        let moment = Moment(minute: time.shown, ahead: max(now - time.shown, 0), lead: lead)
        ZStack {
            Color.clear
            DialCanvas(face: face, theme: theme).equatable().id(face).transition(.opacity)
            HoursCanvas(ring: model.ring, measure: model.measure, face: face, theme: theme, moment: moment, grown: grown)
            if face == .wheel { WheelNames(moment: moment, size: size, is12Hour: words.hasHalves) }
            Fact(text: fact, ground: theme).offset(y: size * 0.135).opacity(face == .wheel ? 0 : 1 - fold)
            if let hands = face.hands(theme) {
                HandsView(hands: hands, moment: moment, isRunning: isRunning && time.isLive, fold: fold, size: size)
                    .shadow(color: theme.shade, radius: 1.5, y: 1.5)
            }
            Middle(time: words.clock(time.told), fact: fact, isPlain: face == .wheel, fold: face == .wheel ? 1 : fold, size: size)
            MarkView(kind: face.mark, theme: theme, size: size, moment: moment, isFixed: face == .wheel)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)  // the page says all of it in one piece (`RingSpeech`)
        .contentShape(.circle.inset(by: -10))
        .gesture(turning)
        .fixedPlaceSize()
        .onChange(of: model.measure) { grow() }
        .animation(isStill ? nil : .easeOut(duration: 0.25), value: face)
        .onChange(of: face) {
            // The new clock comes with its hands folded and swings them out.
            fold = face == .wheel ? 0 : 1
            withAnimation(isStill ? nil : .spring(response: 0.62, dampingFraction: 0.6)) { fold = 0 }
            grow()
        }
        .onChange(of: model.ring.range == nil) { grow() }
        .onChange(of: Pose(isTurning: time.isTurning, tellsTime: time.isLive && !time.isTurning)) { _, pose in
            let motion = pose.isTurning ? Animation.spring(response: 0.3, dampingFraction: 1)
                : .spring(response: 0.52, dampingFraction: 0.62)
            withAnimation(isStill ? nil : motion) { (fold, lead) = (pose.isTurning ? 1 : 0, pose.tellsTime ? 1 : 0) }
        }
        .onChange(of: isStill, initial: true) { time.isStill = isStill }
        .onChange(of: isTouched) {
            guard !isTouched else { return }
            isSpent = false
            guard finger != nil else { return }
            finger = nil
            time.release(velocity: 0)
        }
        .task(id: isTouched) {
            guard isTouched, (try? await Task.sleep(for: .milliseconds(450))) != nil, finger?.hasTurned == false else { return }
            (finger, isSpent) = (nil, true)
            time.release(velocity: 0)
            held()
        }
        .sensoryFeedback(.selection, trigger: model.measure)
        .sensoryFeedback(.impact(weight: .medium), trigger: isSpent) { $1 }
    }

    private var fact: String { model.fact ?? news ?? "" }

    private func grow() {
        guard !isStill else { return }
        grown = 0.15
        withAnimation(.settle) { grown = 1 }
    }

    // MARK: Touch

    private var turning: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($isTouched) { _, state, _ in state = true }
            .onChanged { value in
                let angle = angle(value.location)
                guard var finger else {
                    guard !isSpent else { return }
                    model.time.hold()
                    return self.finger = Finger(angle: angle)
                }
                if !finger.hasTurned {
                    guard hypot(value.translation.width, value.translation.height) > 4 else { return }
                    finger.hasTurned = true
                    finger.angle = angle
                }
                let minutes = face.dial.minutes(turned: remainder(angle - finger.angle, 2 * .pi))
                finger.angle = angle
                finger.turns.append((value.time, minutes))
                finger.turns.removeAll { value.time.timeIntervalSince($0.time) > 0.07 }
                self.finger = finger
                model.time.pull(by: minutes)
            }
            .onEnded { value in
                defer { finger = nil }
                guard let finger else { return }
                guard finger.hasTurned else { return tap(value.location) }
                let turns = finger.turns.filter { value.time.timeIntervalSince($0.time) <= 0.07 }
                let minutes = turns.dropFirst().reduce(0) { $0 + $1.minutes }
                let span = turns.first.map { value.time.timeIntervalSince($0.time) } ?? 0
                model.time.release(velocity: span > 0.008 ? minutes / span : 0)
            }
    }

    /// Clockwise from the top.
    private func angle(_ place: CGPoint) -> Double { atan2(place.x - size / 2, size / 2 - place.y) }

    /// On the hours: goes there. In the middle: back to now.
    private func tap(_ place: CGPoint) {
        let time = model.time
        guard hypot(place.x - size / 2, place.y - size / 2) > size / 2 * 0.7 else {
            return time.isLive ? time.release(velocity: 0) : time.go(to: time.range.upperBound)
        }
        let moment = face.dial.moment(at: angle(place), shown: time.isLive ? max(now, time.shown) : time.shown)
        time.go(to: moment >= time.range.upperBound - 5 ? time.range.upperBound : (moment / 5).rounded() * 5)
    }
}

/// What the clock shows: the minute in hand and, as far as `lead` goes, on from there to now.
private struct Moment {
    var minute: Double
    var ahead: Double
    var lead: Double

    var shown: Double { minute + ahead * lead }
    /// Counted from the start of a week, so that an hour that ends turns on and not back.
    var hourHand: Angle { .degrees(shown.truncatingRemainder(dividingBy: 10_080) / 2) }
}

/// What of a clock stands still: drawn once.
private struct DialCanvas: View, Equatable {
    var face: ClockFace
    var theme: Theme

    var body: some View {
        Canvas { context, size in
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: size.width / 200, y: size.height / 200)
            face.draw(&context, theme)
        }
    }
}

/// Drawn again for every frame while it turns, and not at rest.
private struct HoursCanvas: View, Animatable {
    var ring: Ring
    var measure: Measure
    var face: ClockFace
    var theme: Theme
    var moment: Moment
    var grown: Double

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(grown, moment.lead) }
        set { (grown, moment.lead) = (newValue.first, newValue.second) }
    }

    var body: some View {
        let hours = ClockHours(ring: ring, measure: measure, face: face, theme: theme, shown: moment.shown, grown: grown)
        // The bars of a clock may stand out of its frame a little, its signs do.
        Canvas { context, size in
            context.translateBy(x: size.width / 2, y: size.height / 2)
            hours.draw(&context, radius: size.width / 2 - 8)
        }
        .padding(-8)
    }
}

/// Parts of a hand, drawn around the middle of the clock.
private struct Hand: View {
    var parts: [ClockFace.Part]
    var size: Double

    var body: some View {
        let place = CGAffineTransform(translationX: size / 2, y: size / 2).scaledBy(x: size / 200, y: size / 200)
        ZStack {
            ForEach(parts) { part in
                if let width = part.width {
                    part.path.applying(place).stroke(part.color, style: StrokeStyle(lineWidth: width * size / 200, lineCap: .round))
                } else {
                    part.path.applying(place).fill(part.color, style: FillStyle(eoFill: true))
                }
            }
        }
        .frame(width: size, height: size)
    }
}

/// The hands. Folding, they draw into the middle; coming out they turn the last bit into place.
private struct HandsView: View, Animatable {
    var hands: ClockFace.Hands
    var moment: Moment
    var isRunning: Bool
    var fold: Double
    var size: Double

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(fold, moment.lead) }
        set { (fold, moment.lead) = (newValue.first, newValue.second) }
    }

    var body: some View {
        // Nothing can be drawn at a length of nothing.
        let hour = moment.hourHand, out = max(1 - fold, 0.001), swing = Angle.degrees(-26 * fold)
        ZStack {
            Hand(parts: hands.hour, size: size).scaleEffect(x: 1, y: out).rotationEffect(hour + swing)
            Hand(parts: hands.minute, size: size).scaleEffect(x: 1, y: out).rotationEffect(hour * 12 + swing * 1.7)
            if isRunning {
                TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 1)) { context in
                    let second = context.date.timeIntervalSinceReferenceDate.rounded(.down).truncatingRemainder(dividingBy: 60)
                    Hand(parts: hands.second, size: size).rotationEffect(.degrees(second * 6))
                }
                .scaleEffect(out).transition(.opacity)
            }
            Hand(parts: hands.hub, size: size).opacity(out > 0.02 ? 1 : 0)
        }
        .animation(.easeOut(duration: 0.15), value: isRunning)
    }
}

/// The middle that opens while the clock turns: the time in figures, and what is known about it.
private struct Middle: View, Animatable {
    var time: (time: String, half: String?)
    var fact: String
    /// Always open, and without a plate.
    var isPlain: Bool
    var fold: Double
    var size: Double
    @ScaledMetric(relativeTo: .title) private var grows = 1.0

    nonisolated var animatableData: Double {
        get { fold }
        set { fold = newValue }
    }

    var body: some View {
        let figure = size * (isPlain ? 0.115 : 0.1) * min(grows, 1.1), clear = min(max((fold - 0.45) / 0.45, 0), 1)
        ZStack {
            if !isPlain { Circle().fill(Color.raised).shadow(color: .black.opacity(0.12), radius: 9, y: 5) }
            VStack(spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: figure * 0.08) {
                    Text(time.time).font(.figure(figure, .semibold)).monospacedDigit().tracking(-0.8).foregroundStyle(Color.ink)
                    if let half = time.half {
                        Text(half).font(.system(size: figure * 0.42, weight: .bold)).foregroundStyle(Color.ink2)
                    }
                }
                Text(fact.isEmpty ? " " : fact)
                    .font(.system(size: max(12, size * 0.037), weight: .medium)).foregroundStyle(Color.ink2)
            }
            .fixedSize().opacity(clear)
        }
        .frame(width: size * 0.43, height: size * 0.43)
        .scaleEffect(isPlain ? 1 : max(fold, 0))
        .opacity(min(max(fold * 3, 0), 1))
    }
}

/// What is known, while the hands are out: small, under the middle, and still to be read when a hand passes.
private struct Fact: View {
    var text: String
    var ground: Theme

    var body: some View {
        Text(text.isEmpty ? " " : text).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color.ink2).fixedSize()
            .padding(.horizontal, 7).padding(.vertical, 1)
            .background { if !text.isEmpty { Capsule().fill(ground.color(.ground).opacity(0.72)).blur(radius: 3) } }
    }
}

/// Points at the moment shown, across the bars. On the wheel it stands at the top.
private struct MarkView: View, Animatable {
    var kind: ClockFace.Mark
    var theme: Theme
    var size: Double
    var moment: Moment
    var isFixed: Bool

    nonisolated var animatableData: Double {
        get { moment.lead }
        set { moment.lead = newValue }
    }

    var body: some View {
        MarkCanvas(kind: kind, theme: theme, size: size).equatable().rotationEffect(isFixed ? .zero : moment.hourHand)
    }
}

private struct MarkCanvas: View, Equatable {
    var kind: ClockFace.Mark
    var theme: Theme
    var size: Double

    var body: some View {
        Canvas { context, box in
            context.translateBy(x: box.width / 2, y: box.height / 2)
            context.scaleBy(x: size / 200, y: size / 200)
            let ground = theme.color(.ground), spark = theme.color(.spark), line = ClockFace.spoke(0, 78.5, 101.5)
            context.stroke(line, with: .color(ground), style: StrokeStyle(lineWidth: 6, lineCap: .round))
            context.stroke(line, with: .color(spark), style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
            switch kind {
            case .line: break
            case .corner:
                let corner = Path { path in
                    path.addLines([CGPoint(x: 0, y: -83), CGPoint(x: 4.6, y: -75.4), CGPoint(x: -4.6, y: -75.4)])
                    path.closeSubpath()
                }
                context.fill(corner, with: .color(spark))
                context.stroke(corner, with: .color(ground), lineWidth: 1)
            case .ball:
                let ball = ClockFace.circle(4.4, CGPoint(x: 0, y: -78.5))
                context.fill(ball, with: .color(spark))
                context.stroke(ball, with: .color(ground), lineWidth: 1.6)
            }
        }
        .padding(-10)
    }
}

/// The hours of the wheel turn with it and stay upright. The sun stands at noon, the moon at midnight.
private struct WheelNames: View, Animatable {
    var moment: Moment
    var size: Double
    var is12Hour: Bool

    nonisolated var animatableData: Double {
        get { moment.lead }
        set { moment.lead = newValue }
    }

    var body: some View {
        let dial = Dial(isWheel: true, bars: 144), shown = moment.shown
        ZStack {
            ForEach(0..<8, id: \.self) { i in
                let place = ClockFace.at(dial.angle(of: Double(i) * 180, shown: shown) / (2 * .pi), size * 0.33)
                VStack(spacing: 1) {
                    if i == 0 || i == 4 {
                        Image(systemName: i == 0 ? "moon" : "sun.max")
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.ink3)
                    }
                    Text(String(!is12Hour ? i * 3 : i % 4 == 0 ? 12 : i * 3 % 12))
                        .font(.figure(17, .semibold)).foregroundStyle(Color.ink)
                }
                .offset(x: place.x, y: place.y)
            }
        }
    }
}
