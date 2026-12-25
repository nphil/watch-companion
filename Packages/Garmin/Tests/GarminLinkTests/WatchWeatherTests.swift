import Foundation
import Testing
import WatchLink
@testable import GarminLink

struct WatchWeatherTests {
    private static let hourly = "https://api.invalid/weather/v2/forecast/hour?lat=1&lon=2"

    private static func hour(_ number: Int, _ rest: String) -> String {
        "{\"epochSeconds\": \(1_800_000_000 + number * 3600), \(rest)}"
    }

    private static func read(_ body: String, from address: String = hourly, status: Int = 200) -> [WeatherHour]? {
        WatchWeather.hours(WebRequest(id: 1, address: address, format: .raw), .content(Array(body.utf8), status: status))
    }

    @Test func readsTheHoursItCanAndKeepsTheirOrder() throws {
        let body = "[" + [
            Self.hour(1, #""temp": {"value": 50, "units": "FAHRENHEIT"}, "precipProb": 80, "icon": 17, "description": "Rain""#),
            Self.hour(0, #""temp": {"value": 10, "units": "CELSIUS"}, "precipProb": 0, "icon": 5"#),
            Self.hour(2, #""precipProb": 90"#),
        ].joined(separator: ",") + "]"
        let hours = try #require(Self.read(body))
        #expect(hours.map(\.sky) == [.dry, .rain] && hours.map { $0.celsius.rounded() } == [10, 10])
        #expect(hours[1].start.timeIntervalSince(hours[0].start) == 3600)
    }

    @Test(arguments: [(27, 90, 20, .storm), (38, 60, -2, .snow), (40, 70, 0, .ice), (17, 40, 8, .dry), (15, 60, 8, .rain),
                      (15, 60, -3, .snow)] as [(Int, Int, Int, WeatherHour.Sky)])
    func theSkyComesFromChanceAndPicture(icon: Int, chance: Int, degrees: Int, sky: WeatherHour.Sky) {
        let hour = Self.hour(0, #""temp": {"value": \#(degrees), "units": "CELSIUS"}, "precipProb": \#(chance), "icon": \#(icon)"#)
        #expect(Self.read("[\(hour)]")?.first?.sky == sky)
    }

    @Test func otherAnswersAreNoForecast() {
        #expect(Self.read("[]") == nil && Self.read("{}") == nil && Self.read("<html>") == nil)
        let one = "[" + Self.hour(0, #""temp": {"value": 1, "units": "CELSIUS"}"#) + "]"
        #expect(Self.read(one)?.count == 1 && Self.read(one, status: 401) == nil)
        #expect(Self.read(one, from: "https://api.invalid/weather/v2/forecast/day") == nil)
    }
}
