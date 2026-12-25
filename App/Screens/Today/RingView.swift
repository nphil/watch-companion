import ScreenData
import SwiftUI

/// The day as a ring that turns under a mark, the time in its middle and the round window at its shoulder.
struct RingView: View {
    @Bindable var model: TodayModel
    var layout: RingLayout
    var words: Words
    /// Said under the time while nothing more is known, like "Syncing".
    var news: String?
    var isSmall: Bool

    @State private var grown = 1.0
    @State private var saidDaylight = false
    @State private var finger: Finger?
    /// False again also when the system takes the finger away, which ends no drag.
    @GestureState private var isTouched = false
    /// How often the app came back to the front. The ring is then drawn anew: after two and a half hours in the background
    /// some pieces still had their drawing from before (2026-12-25).
    @State private var visits = 0
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var isStill

    private struct Finger {
        var angle: Double
        var began: CGPoint
        var hasTurned = false
        /// The turns of the last moments, for the speed at the end.
        var turns: [(time: Date, minutes: Double)] = []
    }

    var body: some View {
        let time = model.time
        ZStack {
            Color.clear
            RingDisc(ring: model.ring, measure: model.measure, layout: layout, time: time, grown: grown).id(visits)
            RingSigns(ring: model.ring, time: time, layout: layout)
            RingNames(time: time, layout: layout, words: words, isSmall: isSmall)
            RingCentre(model: model, words: words, news: news, saidDaylight: saidDaylight, isSmall: isSmall)
            Capsule().fill(Color.ink).frame(width: 3, height: layout.size * 0.23)
                .offset(y: -layout.radius - 6 + layout.size * 0.115)
        }
        .frame(width: layout.size, height: layout.size)
        .accessibilityHidden(true)  // the page says all of it in one piece (`RingSpeech`)
        .contentShape(.circle)
        .gesture(turning)
        .overlay {
            RingWindow(model: model, layout: layout, words: words, isSmall: isSmall)
                .offset(x: layout.windowPlace, y: -layout.windowPlace)
        }
        .fixedPlaceSize()
        .onChange(of: model.measure) {
            guard !isStill else { return }
            grown = 0.15
            withAnimation(.settle) { grown = 1 }
        }
        .onChange(of: isStill, initial: true) { time.isStill = isStill }
        .onChange(of: phase) { if $0 == .background { visits += 1 } }
        .onChange(of: isTouched) {
            guard !isTouched, finger != nil else { return }
            finger = nil
            time.release(velocity: 0)
        }
        .sensoryFeedback(.selection, trigger: model.measure)
        .task(id: saidDaylight) {
            guard saidDaylight, (try? await Task.sleep(for: .seconds(2))) != nil else { return }
            saidDaylight = false
        }
    }

    // MARK: Touch

    private var turning: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($isTouched) { _, state, _ in state = true }
            .onChanged { value in
                let angle = angle(value.location)
                guard var finger else {
                    model.time.hold()
                    return self.finger = Finger(angle: angle, began: value.startLocation)
                }
                if !finger.hasTurned {
                    guard hypot(value.translation.width, value.translation.height) > 4 else { return }
                    finger.hasTurned = true
                    finger.angle = angle
                }
                // The short way round. Clockwise pulls earlier hours under the mark.
                let turn = remainder(angle - finger.angle, 2 * .pi), minutes = -turn / (2 * .pi) * 1440
                finger.angle = angle
                finger.turns.append((value.time, minutes))
                finger.turns.removeAll { value.time.timeIntervalSince($0.time) > 0.07 }
                self.finger = finger
                model.time.pull(by: minutes)
            }
            .onEnded { value in
                defer { finger = nil }
                guard let finger, finger.hasTurned else { return tap(value.location) }
                let turns = finger.turns.filter { value.time.timeIntervalSince($0.time) <= 0.07 }
                let minutes = turns.dropFirst().reduce(0) { $0 + $1.minutes }
                let span = turns.first.map { value.time.timeIntervalSince($0.time) } ?? 0
                model.time.release(velocity: span > 0.008 ? minutes / span : 0)
            }
    }

    private func angle(_ place: CGPoint) -> Double { atan2(place.x - layout.radius, layout.radius - place.y) }

    private func tap(_ place: CGPoint) {
        let time = model.time, x = place.x - layout.radius, y = place.y - layout.radius
        guard let moment = layout.moment(x: x, y: y, shown: time.shown), time.range.contains(moment) else {
            return time.release(velocity: 0)
        }
        saidDaylight = abs(hypot(x, y) - layout.sun) < 12 && model.ring.isLight(at: moment)
            && model.ring.doing(at: moment) == nil && model.ring.stage(at: moment) == nil
        time.go(to: (moment / 5).rounded() * 5)
    }
}

/// The time under the mark and one line for what is known about it.
struct RingCentre: View {
    var model: TodayModel
    var words: Words
    var news: String?
    var saidDaylight: Bool
    var isSmall: Bool
    @ScaledMetric(relativeTo: .title) private var grows = 1.0

    var body: some View {
        let clock = words.clock(model.time.told), size = (isSmall ? 32 : 39) * min(grows, 1.12)
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: size * 0.05) {
                Text(clock.time).font(.figure(size)).tracking(-0.8)
                if let half = clock.half {
                    Text(half).font(.system(size: size * 0.44, weight: .semibold)).foregroundStyle(Color.ink2)
                }
            }
            .foregroundStyle(Color.ink).fixedSize()
            Text(saidDaylight ? "Daylight" : model.fact ?? news ?? " ")
                .font(.system(size: isSmall ? 15 : 17)).foregroundStyle(Color.ink2).fixedSize()
        }
        .opacity(model.time.told == 0 ? 0 : 1)
    }
}

extension TodayModel {
    /// What is known about the moment shown. On the newest reading the news come first.
    var fact: String? {
        let t = time.told
        guard ring.range != nil else { return nil }
        if !ring.isWorn(at: t) { return "Not worn" }
        if let stage = ring.stage(at: t) { return stage.state }
        if let doing = ring.doing(at: t) { return doing.title }
        return ring.sunEdge(at: t).map { $0.isRise ? "Sunrise" : "Sunset" }
    }

    /// The value of the chosen measure at the moment shown. Steps are the day's, up to then.
    func value(_ words: Words) -> String? {
        guard ring.isWorn(at: time.told) else { return nil }
        if measure == .steps { return ring.daySoFar(at: time.told).map { words.number(Double($0.steps)) } }
        return ring.value(measure, at: time.told).map { String(Int($0.rounded())) }
    }
}

/// The round window: the value under the mark. A tap shows the next measure.
struct RingWindow: View {
    var model: TodayModel
    var layout: RingLayout
    var words: Words
    var isSmall: Bool

    var body: some View {
        let value = model.value(words), isLong = (value?.count ?? 0) > 3
        Button { model.measure = model.nextMeasure } label: {
            ZStack {
                Circle().fill(Color.ground).padding(-9)
                Circle().fill(Color.raised)
                if let value {
                    VStack(spacing: 0) {
                        Text(value).font(.figure(isLong ? (isSmall ? 22 : 26) : (isSmall ? 28 : 34), .semibold))
                            .foregroundStyle(model.measure.color)
                            .minimumScaleFactor(0.7).lineLimit(1)
                        Text(model.measure.unit).font(.system(size: 12)).foregroundStyle(Color.ink2)
                    }
                    .padding(.horizontal, 12)
                } else if model.ring.range != nil {
                    if model.ring.isWorn(at: model.time.told) {
                        // Worn, but this measure rests, as stress does during a workout.
                        Image(systemName: model.measure.symbol).font(.system(size: 24)).foregroundStyle(Color.ink3)
                    } else {
                        Image(.watchOff).resizable().frame(width: 28, height: 28).foregroundStyle(Color.ink3)
                    }
                }
            }
            .frame(width: layout.window * 2, height: layout.window * 2)
            .contentShape(.circle)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Showing \(model.measure.rawValue). Show \(model.nextMeasure.rawValue)")
    }
}
