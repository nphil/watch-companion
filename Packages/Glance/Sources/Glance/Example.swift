import Foundation
import ScreenData

extension Glance {
    /// A made-up day, for iOS's list of widgets before a watch has said anything.
    public static func example(now: Double) -> Glance {
        let wake = Double(Clock.day(of: now - 420)) * 1440 + 410, asleep = wake - 452
        var glance = Glance()
        (glance.heart, glance.energy) = (.init(68, at: now), .init(64, at: now))
        (glance.stress, glance.steps) = (.init(24, at: now), .init(6240, at: now))
        glance.battery = .init(percent: 72, daysLeft: 21, minute: now)

        let end = (now / Bars.length).rounded(.up) * Bars.length, start = end - Double(Bars.count) * Bars.length
        glance.bars = Bars(measure: .energy, start: start, heights: (0..<Bars.count).map { index in
            let minute = start + Double(index) * Bars.length
            // Down through the day, up through the night.
            let level = minute < asleep ? 38 - (minute - asleep) / 14
                : minute < wake ? 38 + (minute - asleep) / 9 : 88 - (minute - wake) / 16
            return UInt8(min(max(level + 3 * sin(minute / 47), 6), 96))
        })
        let parts: [(SleepStage, Double)] = [
            (.light, 24), (.deep, 48), (.light, 52), (.dreaming, 22), (.light, 40), (.deep, 34), (.light, 46), (.dreaming, 38),
            (.awake, 9), (.light, 61), (.dreaming, 44), (.light, 34),
        ]
        var stages: [Stretch<SleepStage>] = [], minute = asleep
        for (stage, length) in parts {
            stages.append(Stretch(stage, minute, minute + length))
            minute += length
        }
        glance.night = .slept(.init(start: asleep, end: wake, stages: stages, asleep: 443, score: 84))
        return glance
    }
}
