import Foundation
import WatchLink

/// The forecast the watch fetches for itself, read as it passes through the phone.
public enum WatchWeather {
    private struct Measure: Decodable { var value: Double, units: String }

    private struct Hour: Decodable {
        var epochSeconds: Double
        var temp: Measure
        /// In percent.
        var precipProb: Double?
        /// The number of the picture the watch shows.
        var icon: Int?
    }

    /// What cannot be read is left out, and the rest still counts.
    private struct Lenient: Decodable {
        var hour: Hour?
        init(from decoder: any Decoder) { hour = try? Hour(from: decoder) }
    }

    /// Nil for any other answer.
    public static func hours(_ request: WebRequest, _ answer: WebAnswer) -> [WeatherHour]? {
        guard case .content(let bytes, status: 200, _) = answer,
              URLComponents(string: request.address)?.path.hasSuffix("/forecast/hour") == true,
              let list = try? JSONDecoder().decode([Lenient].self, from: Data(bytes)) else { return nil }
        let hours = list.compactMap(\.hour).map { hour in
            let celsius = celsius(hour.temp)
            return WeatherHour(start: Date(timeIntervalSince1970: hour.epochSeconds), sky: sky(hour, celsius), celsius: celsius)
        }
        return hours.isEmpty ? nil : hours.sorted { $0.start < $1.start }
    }

    private static func celsius(_ temperature: Measure) -> Double {
        switch temperature.units {
        case "FAHRENHEIT": (temperature.value - 32) / 1.8
        case "KELVIN": temperature.value - 273.15
        default: temperature.value
        }
    }

    /// Wet from an even chance on. What falls then tells the picture, and where it shows none, the cold.
    private static func sky(_ hour: Hour, _ celsius: Double) -> WeatherHour.Sky {
        guard let chance = hour.precipProb, chance >= 50 else { return .dry }
        return switch hour.icon ?? 0 {
        case 25...27: .storm
        case 30...38: .snow
        case 39...45: .ice
        case 17...22, 28, 29: .rain
        default: celsius <= 0 ? .snow : .rain
        }
    }
}
