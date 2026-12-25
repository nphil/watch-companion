import ScreenData
import SwiftUI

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

/// The round window at the clock's shoulder: the value at the mark. A tap shows the next measure.
struct ValueWindow: View {
    var model: TodayModel
    var radius: Double
    var words: Words

    var body: some View {
        let value = model.value(words), isLong = (value?.count ?? 0) > 3
        Button { model.measure = model.nextMeasure } label: {
            ZStack {
                Circle().fill(Color.raised)
                if let value {
                    VStack(spacing: 0) {
                        Text(value).font(.figure(radius * (isLong ? 0.5 : 0.67), .semibold)).monospacedDigit()
                            .foregroundStyle(model.measure.color).minimumScaleFactor(0.7).lineLimit(1)
                        Text(model.measure.unit).font(.system(size: 11)).foregroundStyle(Color.ink2)
                    }
                    .padding(.horizontal, 8)
                } else if model.ring.range != nil {
                    if model.ring.isWorn(at: model.time.told) {
                        // Worn, but this measure rests, as stress does during a workout.
                        Image(systemName: model.measure.symbol).font(.system(size: 20)).foregroundStyle(Color.ink3)
                    } else {
                        Image(.watchOff).resizable().frame(width: 24, height: 24).foregroundStyle(Color.ink3)
                    }
                }
            }
            .frame(width: radius * 2, height: radius * 2)
            .contentShape(.circle)
        }
        .buttonStyle(PressStyle())
        .fixedPlaceSize()
        .accessibilityLabel("Showing \(model.measure.rawValue). Show \(model.nextMeasure.rawValue)")
    }
}
