import Foundation
import Synchronization
import Testing
@testable import AppCore

@Suite struct WalkDayTests {
    /// Sunrise at 7:30, sunset at 17:00, on a clock without a zone.
    private let midnight = Date(timeIntervalSinceReferenceDate: 820_000_800)
    private func at(_ hour: Double) -> Date { midnight + hour * 3600 }

    private func day(hours length: Double, now: Double = 0, wet: (Int) -> Double = { _ in 0 }, celsius: (Int) -> Double = { _ in 12 },
                     sky: (Int) -> Forecast.Sky = { _ in .clear }) -> WalkDay {
        WalkDay(light: at(7.5)...at(17), hours: (0..<24).map { hour in
            Forecast.Hour(start: at(Double(hour)), celsius: celsius(hour), wet: wet(hour), wind: 2, sky: sky(hour))
        }, length: length * 3600, notBefore: at(now))
    }

    @Test func aDayIsItsLightAndAnHourAround() {
        let day = day(hours: 4)
        #expect(day.span == at(6.5)...at(18) && day.starts == at(6.5)...at(14))
        // Seen are 6 to 18: one more on both sides.
        #expect(day.hours.first?.start == at(5) && day.hours.last?.start == at(18))
        #expect(day.start(near: at(9.1)) == at(9) && day.start(near: at(9.2)) == at(9.25))
        #expect(day.start(near: at(3)) == at(6.5) && day.start(near: at(20)) == at(14))
        // Longer than the day: with its beginning, not before.
        #expect(self.day(hours: 20).starts == at(6.5)...at(6.5))
    }

    @Test func nobodySetsOffInThePast() {
        let day = day(hours: 3, now: 13.1)
        #expect(day.starts == at(13.1)...at(15) && !day.isOver)
        #expect(day.start(near: at(9)) == at(13.1) && day.start(near: at(14.05)) == at(14))
        // An hour after sunset still is the day, but not for this walk.
        #expect(self.day(hours: 3, now: 15.5).isOver && self.day(hours: 1, now: 16.9).best == nil && !self.day(hours: 1, now: 16.9).isOver)
        #expect(self.day(hours: 20, now: 7).isOver && !self.day(hours: 20).isOver)
    }

    @Test func theWeatherIsThatOfTheHoursOnTheWay() throws {
        let day = day(hours: 3, wet: { $0 == 12 ? 0.8 : 0.1 }, celsius: { Double($0) }, sky: { $0 == 12 ? .rain : .cloudy })
        let morning = try #require(day.weather(from: at(8.5)))
        #expect(morning.celsius == 8...11 && morning.wet == 0.1 && morning.sky == .cloudy && morning.wind == 2)
        let noon = try #require(day.weather(from: at(10)))
        #expect(noon.celsius == 10...12 && noon.wet == 0.8 && noon.sky == .rain)
        #expect(WalkDay(light: at(7)...at(17), hours: [], length: 3600).weather(from: at(9)) == nil)
    }

    @Test func dryComesFirst() throws {
        // Rain until noon.
        let start = try #require(day(hours: 3, wet: { $0 < 12 ? 0.7 : 0 }).best)
        #expect(start >= at(12) && start + 3 * 3600 <= at(17))
        // Rain from noon on.
        let early = try #require(day(hours: 3, wet: { $0 < 12 ? 0 : 0.7 }).best)
        #expect(early + 3 * 3600 <= at(12) && early >= at(7.5))
    }

    @Test func withoutARainTheMildHoursWin() throws {
        let frost = try #require(day(hours: 2, celsius: { Double($0) - 12 }).best)
        #expect(frost == at(15), "as late as it can be and still end in the light")
        let heat = try #require(day(hours: 2, celsius: { Double($0) + 16 }).best)
        #expect(heat == at(7.5), "with the sun")
        let storm = try #require(day(hours: 2, sky: { $0 >= 9 ? .storm : .clear }).best)
        #expect(storm == at(7.5))
        // At a full quarter, not at the minute the sun rises, and not a minute ago.
        let hot = day(hours: 2, celsius: { Double($0) + 16 }).hours
        #expect(WalkDay(light: at(7.12)...at(17), hours: hot, length: 7200).best == at(7.25))
        #expect(WalkDay(light: at(7.12)...at(17), hours: hot, length: 7200, notBefore: at(10.05)).best == at(10.25))
        // All hours alike: two hours after sunrise.
        #expect(day(hours: 2).best == at(9.5))
    }

    @Test func theSunSetsBeforeALateWalkEnds() {
        #expect(day(hours: 4, now: 12.5).best == at(12.5))
        #expect(day(hours: 4, now: 13.5).best == nil)
        // Longer than the light: as near to sunrise as the day has room for it, or another day.
        #expect(day(hours: 11, now: 5).best == at(7) && day(hours: 11, now: 8).best == nil)
    }
}

@Suite struct USWeatherTests {
    private static let place = #"{"properties":{"forecastHourly":"https://api.weather.gov/gridpoints/LWX/55,51/forecast/hourly","timeZone":"America/New_York"}}"#
    private static let hourly = #"""
        {"properties":{"generatedAt":"2026-12-25T04:35:53+00:00","periods":[
        {"number":1,"startTime":"2026-12-24T23:00:00-05:00","endTime":"2026-12-25T00:00:00-05:00","isDaytime":false,"temperature":42,"temperatureUnit":"F","probabilityOfPrecipitation":{"unitCode":"wmoUnit:percent","value":97},"windSpeed":"8 mph","icon":"https://api.weather.gov/icons/land/night/rain,100?size=small","shortForecast":"Rain"},
        {"number":2,"startTime":"2026-12-25T00:00:00-05:00","endTime":"2026-12-25T01:00:00-05:00","isDaytime":false,"temperature":32,"temperatureUnit":"F","probabilityOfPrecipitation":{"unitCode":"wmoUnit:percent","value":null},"windSpeed":"5 to 10 mph","icon":"https://api.weather.gov/icons/land/night/few?size=small","shortForecast":"Mostly Clear"},
        {"number":3,"startTime":"2026-12-25T01:00:00-05:00","endTime":"2026-12-25T02:00:00-05:00","isDaytime":false,"temperature":null,"temperatureUnit":"F","windSpeed":"","icon":null,"shortForecast":""}]}}
        """#
    private static let alerts = #"""
        {"features":[
        {"properties":{"id":"a","event":"Wind Advisory","severity":"Moderate","status":"Actual","effective":"2026-12-24T20:00:00-05:00","onset":null,"expires":"2026-12-25T06:00:00-05:00","ends":null,"description":"Gusts to 50 mph.","instruction":null}},
        {"properties":{"id":"b","event":"Winter Storm Warning","severity":"Severe","status":"Actual","effective":"2026-12-24T20:00:00-05:00","onset":"2026-12-25T03:00:00-05:00","expires":"2026-12-25T06:00:00-05:00","ends":"2026-12-25T18:00:00-05:00","description":"Heavy snow.","instruction":"Stay home."}},
        {"properties":{"id":"c","event":"Test Message","severity":"Severe","status":"Test","effective":"2026-12-24T20:00:00-05:00","expires":"2026-12-25T06:00:00-05:00"}}]}
        """#

    private static let time = Date(timeIntervalSince1970: 1_798_171_200)

    /// The service, or what is left of it. Counts the questions.
    private final class Service: Sendable {
        let asked = Mutex(0), isUp = Mutex(true), clock = Mutex(time)

        func answer(_ url: URL) throws -> (status: Int, body: Data) {
            asked.withLock { $0 += 1 }
            guard isUp.withLock({ $0 }) else { throw URLError(.notConnectedToInternet) }
            let text = switch url.path {
            case "/points/38.57,-78.29": place
            case "/gridpoints/LWX/55,51/forecast/hourly": hourly
            case "/alerts/active": url.query == "point=38.57,-78.29" ? alerts : ""
            default: ""
            }
            return text.isEmpty ? (404, Data("{}".utf8)) : (200, Data(text.utf8))
        }
    }

    private func weather(_ service: Service, _ folder: URL? = nil) -> USWeather {
        USWeather(keeping: folder, now: { service.clock.withLock { $0 } }) { try service.answer($0) }
    }

    @Test func hoursAndWarningsAreRead() async throws {
        let forecast = try #require(try await weather(Service()).forecast(latitude: 38.5703, longitude: -78.2870))
        // The hour without a temperature is left out.
        #expect(forecast.hours.count == 2 && forecast.timeZone == "America/New_York")
        #expect(forecast.hours[0].start == Date(timeIntervalSince1970: 1_798_171_200))
        #expect(abs(forecast.hours[0].celsius - 5.56) < 0.01 && forecast.hours[0].wet == 0.97 && forecast.hours[0].sky == .rain)
        #expect(abs(forecast.hours[1].wind - 4.47) < 0.01 && forecast.hours[1].wet == 0 && forecast.hours[1].sky == .clear)
        // The worst first, and no exercises.
        #expect(forecast.warnings.map(\.title) == ["Winter Storm Warning", "Wind Advisory"])
        #expect(forecast.warnings[0].text == "Heavy snow.\n\nStay home." && forecast.warnings[0].isSevere)
        #expect(forecast.warnings[0].until.timeIntervalSince(forecast.warnings[0].from) == 15 * 3600)
        #expect(forecast.warnings[1].until == Date(timeIntervalSince1970: 1_798_196_400))
    }

    @Test func abroadThereIsNone() async throws {
        let service = Service(), weather = weather(service)
        #expect(try await weather.forecast(latitude: 47.6, longitude: 13) == nil)
        #expect(try await weather.forecast(latitude: 47.6, longitude: 13) == nil)
        #expect(service.asked.withLock { $0 } == 1, "asked once")
    }

    @Test func itIsKeptForTheWay() async throws {
        let folder = URL.temporaryDirectory.appending(path: "weather-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) }
        let service = Service()
        let first = try await weather(service, folder).forecast(latitude: 38.57, longitude: -78.29)
        // Half an hour long nobody is asked again, also by another start of the app.
        #expect(try await weather(service, folder).forecast(latitude: 38.5712, longitude: -78.2891) == first)
        #expect(service.asked.withLock { $0 } == 3)
        // Later, without a connection, it is still there, for half a day.
        service.isUp.withLock { $0 = false }
        service.clock.withLock { $0 += 3 * 3600 }
        #expect(try await weather(service, folder).forecast(latitude: 38.57, longitude: -78.29) == first)
        service.clock.withLock { $0 += 12 * 3600 }
        await #expect(throws: URLError.self) { try await weather(service, folder).forecast(latitude: 38.57, longitude: -78.29) }
        // With one again, a new one.
        service.isUp.withLock { $0 = true }
        #expect(try await weather(service, folder).forecast(latitude: 38.57, longitude: -78.29)?.asOf == service.clock.withLock { $0 })
    }

    @Test(arguments: [("day/skc", Forecast.Sky.clear), ("day/few", .clear), ("night/sct", .someClouds), ("day/bkn", .cloudy), ("day/ovc", .cloudy),
                      ("day/wind_few", .wind), ("night/fog", .fog), ("day/rain_showers,40", .rain), ("day/rain,40/snow,60", .snow),
                      ("day/fzra", .ice), ("night/tsra_sct,20", .storm), ("day/hurricane", .storm), ("day/new_one", .cloudy)])
    func theSkyIsInTheIcon(_ part: String, _ sky: Forecast.Sky) {
        #expect(USWeather.sky("https://api.weather.gov/icons/land/\(part)?size=small") == sky)
    }
}
