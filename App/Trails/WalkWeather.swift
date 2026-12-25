import AppCore
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Observation
import Outland
import ScreenData

/// When to walk: the days the weather is known for, and the time one would set off on each.
@MainActor
@Observable
final class WalkWeather {
    /// Nil until it is known, and where nobody knows it.
    private(set) var forecast: Forecast?
    /// Whether it was asked for in vain: abroad, or without a connection.
    private(set) var isMissing = false
    private(set) var days: [Day] = []
    /// The day looked at, by its number.
    var chosen = 0
    @ObservationIgnored private var moved: [Int: Date] = [:]

    struct Day: Identifiable, Equatable {
        /// Days since 1970 there.
        var id: Int
        var walk: WalkDay
        /// When one would set off: where the weather is best, until the person moves it.
        var start: Date
    }

    @ObservationIgnored private let source: any ForecastSource
    @ObservationIgnored private let now: @MainActor () -> Date
    @ObservationIgnored private var place: MapPlace?

    init(source: any ForecastSource, now: @escaping @MainActor () -> Date) { (self.source, self.now) = (source, now) }

    var zone: TimeZone { forecast.flatMap { TimeZone(identifier: $0.timeZone) } ?? .current }
    var day: Day? { days.first { $0.id == chosen } }

    func setOff(at date: Date) {
        guard let i = days.firstIndex(where: { $0.id == chosen }) else { return }
        days[i].start = date
        moved[chosen] = date
    }

    /// `length`: seconds of walking.
    func load(at place: MapPlace, length: Double) async {
        let isNew = place != self.place
        self.place = place
        if isNew { (forecast, days, moved, isMissing) = (nil, [], [:], false) }
        if forecast == nil {
            let found = try? await source.forecast(latitude: place.latitude, longitude: place.longitude)
            guard !Task.isCancelled, self.place == place else { return }
            forecast = found
            isMissing = found == nil
        }
        plan(length)
    }

    /// The minutes since 1970 that a clock there shows.
    func minute(_ date: Date) -> Double {
        Clock.minute(Int(date.timeIntervalSince1970), offset: zone.secondsFromGMT(for: date))
    }

    private func plan(_ length: Double) {
        guard let forecast, let place, let first = forecast.hours.first?.start, let last = forecast.hours.last?.end else { return }
        let now = now(), zone = zone, sun = Place(latitude: place.latitude, longitude: place.longitude)
        var days: [Day] = []
        // The service has been seen to stand still for days.
        guard last > now else { return isMissing = true }
        for day in Clock.day(of: minute(max(first, now)))...Clock.day(of: minute(last)) {
            let noon = Date(timeIntervalSince1970: Double(day) * 86_400 + 43_200 - Double(zone.secondsFromGMT()))
            let offset = zone.secondsFromGMT(for: noon)
            guard let light = Sun.daylight(day: day, at: sun, offset: offset) else { continue }
            let rise = Date(timeIntervalSince1970: light.rise * 60 - Double(offset))
            let set = Date(timeIntervalSince1970: light.set * 60 - Double(offset))
            let walk = WalkDay(light: rise...set, hours: forecast.hours, length: length, notBefore: now)
            // Over already, or known in part only.
            guard set <= last, !walk.isOver else { continue }
            // A longer walk may not fit where the person had put the shorter one.
            let start = moved[day].map(walk.start) ?? walk.best ?? walk.start(near: light.rise < minute(now) ? now : rise)
            days.append(Day(id: day, walk: walk, start: start))
        }
        let isFirst = self.days.isEmpty
        self.days = days
        if isFirst || day == nil { chosen = (days.first { $0.walk.best != nil } ?? days.first)?.id ?? 0 }
    }
}

/// Asks the web for the forecast, and says which app it is.
enum WeatherWeb {
    private static let session: URLSession = {
        let settings = URLSessionConfiguration.ephemeral
        let info = Bundle.main.infoDictionary ?? [:]
        let name = info["CFBundleDisplayName"] as? String ?? "", version = info["CFBundleShortVersionString"] as? String ?? "0"
        settings.httpAdditionalHeaders = ["User-Agent": "\(name)/\(version) (weather on a trail)"]
        settings.timeoutIntervalForRequest = 15
        return URLSession(configuration: settings)
    }()

    @Sendable static func fetch(_ url: URL) async throws -> (status: Int, body: Data) {
        let (body, answer) = try await session.data(from: url)
        return ((answer as? HTTPURLResponse)?.statusCode ?? 0, body)
    }
}

/// Made-up weather for looking around and for pictures: rain first, a cold clear day, then a mild one.
struct SampleWeather: ForecastSource {
    var now: @Sendable () -> Date

    func forecast(latitude: Double, longitude: Double) async throws -> Forecast? {
        let zone = TimeZone.current
        let hour = (now().timeIntervalSince1970 / 3600).rounded(.down) * 3600
        let hours = (0..<150).map { i -> Forecast.Hour in
            let start = Date(timeIntervalSince1970: hour + Double(i) * 3600)
            let clock = Double((Int(start.timeIntervalSince1970) + zone.secondsFromGMT(for: start)) / 3600 % 24), day = i / 24
            let warmth = [4.0, 1, 6, 9, 7, 3, 5][min(day, 6)] + 5 * sin((clock - 9) / 24 * 2 * .pi)
            let wet = max(0, [0.7, 0.05, 0.1, 0.55, 0.2, 0.05, 0.3][min(day, 6)] * (0.7 + 0.5 * sin(Double(i) / 4)))
            let sky: Forecast.Sky = wet > 0.5 ? .rain : wet > 0.3 ? .cloudy : wet > 0.12 ? .someClouds : .clear
            return Forecast.Hour(start: start, celsius: warmth, wet: wet, wind: 2 + 2 * sin(Double(i) / 7), sky: sky)
        }
        let warning = Forecast.Warning(id: "sample", title: "Wind Advisory", text: "Gusts up to 45 mph on the ridges.", isSevere: false,
                                       from: Date(timeIntervalSince1970: hour), until: Date(timeIntervalSince1970: hour + 18 * 3600))
        return Forecast(hours: hours, warnings: [warning], timeZone: zone.identifier, asOf: now())
    }
}
