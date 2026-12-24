import Foundation
import ScreenData

extension Words {
    /// The time of something old, so that it stays true however long it stands there: "9:41 AM", "Mon", "Dec 6".
    public func stamp(_ minute: Double, now: Double) -> String {
        let day = Clock.day(of: minute), days = Clock.day(of: now) - day
        return days <= 0 ? time(minute) : days < 7 ? shortWeekday(day) : date(day)
    }

    /// The same for the round places of the Lock Screen: "9:41".
    public func shortStamp(_ minute: Double, now: Double) -> String {
        Clock.day(of: minute) >= Clock.day(of: now) ? clock(minute).time : stamp(minute, now: now)
    }
}

/// What someone can ask for by voice.
public enum AskedValue: String, CaseIterable, Sendable {
    case energy, heart, steps, sleep, battery
}

extension Glance {
    /// A whole short sentence, and its number: sleep in minutes. Nil where nothing is known.
    public func answer(_ asked: AskedValue, now: Double, _ words: Words) -> (text: String, value: Int)? {
        switch asked {
        case .energy: energy.map { ("Energy \(Self.was($0, now, words)).", $0.value) }
        case .heart: heart.map { ("Heart rate \(Self.was($0, now, words)).", $0.value) }
        case .steps:
            steps.map { reading in
                let count = "\(words.number(Double(reading.value))) steps"
                let isToday = Clock.day(of: reading.minute) == Clock.day(of: now)
                let when = !isToday ? " \(Self.when(reading.minute, now, words))"
                    : Self.isOld(reading.minute, at: now) ? " by \(words.time(reading.minute))" : " today"
                return (count + when + ".", reading.value)
            }
        case .sleep:
            switch night {
            case .slept(let night):
                ("\(Self.spoken(night.asleep))\(isNightOld(at: now) ? " in the night to \(words.weekday(Clock.day(of: night.end)))" : "")."
                    + (night.score.map { " Score \($0)." } ?? ""), Int(night.asleep.rounded()))
            case .notWorn, nil: nil
            }
        case .battery:
            battery.map { battery in
                let days = battery.daysLeft.map { ", \($0) \($0 == 1 ? "day" : "days") left" } ?? ""
                return isBatteryOld(at: now)
                    ? ("\(battery.percent) percent \(Self.when(battery.minute, now, words)).", battery.percent)
                    : ("\(battery.percent) percent\(days).", battery.percent)
            }
        }
    }

    private static func was(_ reading: Reading, _ now: Double, _ words: Words) -> String {
        isOld(reading.minute, at: now) ? "was \(reading.value) \(when(reading.minute, now, words))" : "is \(reading.value)"
    }

    /// "at 9:41 AM", "on Monday", "on Dec 6".
    private static func when(_ minute: Double, _ now: Double, _ words: Words) -> String {
        let day = Clock.day(of: minute), days = Clock.day(of: now) - day
        return days <= 0 ? "at \(words.time(minute))" : "on \(days < 7 ? words.weekday(day) : words.date(day))"
    }

    /// "7 hours 12 minutes": Siri would read the letters of the short form.
    private static func spoken(_ minutes: Double) -> String {
        let all = Int(minutes.rounded()), (hours, rest) = (all / 60, all % 60)
        func count(_ number: Int, _ name: String) -> String { "\(number) \(name)\(number == 1 ? "" : "s")" }
        return [hours > 0 ? count(hours, "hour") : nil, rest > 0 || hours == 0 ? count(rest, "minute") : nil]
            .compactMap(\.self).joined(separator: " ")
    }
}
