import Foundation
import ScreenData
import WatchLink

/// The weather of the next hours, as the watch last fetched it for itself. It holds no place.
enum Skies {
    private static let key = "sky.hours"

    static func keep(_ hours: [WeatherHour]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(hours), forKey: key)
    }

    /// Those that are not over, on this iPhone's clock.
    static func ahead(now: Date = .now) -> [Briefing.Hour] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let hours = try? JSONDecoder().decode([WeatherHour].self, from: data) else { return [] }
        return hours.filter { $0.start + 3600 > now }.map { hour in
            let offset = TimeZone.current.secondsFromGMT(for: hour.start)
            return Briefing.Hour(start: Clock.minute(Int(hour.start.timeIntervalSince1970), offset: offset),
                                 sky: Briefing.Hour.Sky(rawValue: hour.sky.rawValue) ?? .dry, celsius: hour.celsius)
        }
    }
}

extension Briefing {
    /// Of this moment, from the real watch. Waits for its data to be opened: the watch may ask before that.
    @MainActor
    static func now() async -> Briefing? {
        let link = LinkModel.shared, now = Glances.now, offset = TimeZone.current.secondsFromGMT()
        guard await link.homeSource() != nil else { return nil }
        return await link.read { store in
            Briefing(try Facts(Pages(store: store, phoneOffset: offset), now: now), now: now, words: Words())
        }
    }
}

extension Briefing.Facts {
    /// What the watch's data says, with the forecast and the calendar of now, or with rain in the afternoon for a made-up
    /// watch.
    init(_ pages: Pages, now: Double, isSample: Bool = false) throws {
        self = try pages.briefing(now: now)
        if isSample {
            let midnight = Double(Clock.day(of: now)) * 1440
            hours = (0..<24).map { hour in
                Briefing.Hour(start: midnight + Double(hour) * 60, sky: (14..<18).contains(hour) ? .rain : .dry,
                              celsius: 9 - abs(Double(hour) - 14) / 2)
            }
            return
        }
        hours = Skies.ahead()
        if let next = PhoneCalendar.next() {
            // Within a day from now: an earlier time is tomorrow's.
            let at = Double(Clock.day(of: now) * 1440 + next.minuteOfDay)
            event = (at < now.rounded(.down) ? at + 1440 : at, next.title)
        }
    }
}
