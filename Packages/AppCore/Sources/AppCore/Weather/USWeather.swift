import Foundation

/// The U.S. National Weather Service: free, without a key, in the public domain, and for the United States only. It asks
/// every app to say who it is (https://www.weather.gov/documentation/services-web-api).
public actor USWeather: ForecastSource {
    /// Status and body of an answer. Throws without a connection.
    public typealias Fetch = @Sendable (URL) async throws -> (status: Int, body: Data)

    private let fetch: Fetch
    private let folder: URL?
    private let now: @Sendable () -> Date
    /// Places outside the United States that were asked for.
    private var abroad: Set<String> = []

    /// The service makes a new one every hour.
    static let lasts = 1800.0
    /// Without a connection an older one is better than none, for half a day.
    static let lastsOffline = 43_200.0

    /// `folder`: where forecasts stay for the way without a connection.
    public init(keeping folder: URL? = nil, now: @escaping @Sendable () -> Date = { .now }, fetch: @escaping Fetch) {
        (self.folder, self.now, self.fetch) = (folder, now, fetch)
    }

    public func forecast(latitude: Double, longitude: Double) async throws -> Forecast? {
        // About a kilometre: its own squares are two and a half wide.
        let key = String(format: "%.2f,%.2f", locale: Locale(identifier: "en_US_POSIX"), latitude, longitude)
        guard !abroad.contains(key) else { return nil }
        let known = kept(key)
        if let known, now().timeIntervalSince(known.asOf) < Self.lasts { return known }
        do {
            guard let new = try await load(key) else {
                abroad.insert(key)
                return nil
            }
            keep(new, key)
            return new
        } catch {
            if let known, now().timeIntervalSince(known.asOf) < Self.lastsOffline { return known }
            throw error
        }
    }

    private func load(_ point: String) async throws -> Forecast? {
        let place = try await fetch(URL(string: "https://api.weather.gov/points/\(point)")!)
        if place.status == 404 { return nil }
        let square = try Self.read(Square.self, place).properties
        async let alerts = fetch(URL(string: "https://api.weather.gov/alerts/active?point=\(point)")!)
        let hours = try await Self.read(Hourly.self, fetch(square.forecastHourly)).properties.periods.compactMap(\.hour)
        guard !hours.isEmpty else { throw URLError(.cannotParseResponse) }
        // A forecast without its warnings would keep quiet about them.
        let warnings = try await Self.read(Alerts.self, alerts).features.compactMap(\.properties.warning)
        return Forecast(hours: hours, warnings: warnings.sorted { $0.isSevere && !$1.isSevere },
                        timeZone: square.timeZone, asOf: now())
    }

    private static func read<Value: Decodable>(_: Value.Type, _ answer: (status: Int, body: Data)) throws -> Value {
        guard answer.status == 200 else { throw URLError(.badServerResponse) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Value.self, from: answer.body)
    }

    // MARK: Kept for the way

    private func file(_ key: String) -> URL? { folder?.appending(path: "\(key).json") }

    private func kept(_ key: String) -> Forecast? {
        file(key).flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Forecast.self, from: $0) }
    }

    private func keep(_ forecast: Forecast, _ key: String) {
        guard let folder, let file = file(key) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(forecast).write(to: file, options: .atomic)
        // What is older than that is of no use to anybody.
        let old = now() - 2 * Self.lastsOffline
        for file in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [] {
            let made = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let made, made < old { try? FileManager.default.removeItem(at: file) }
        }
    }

    // MARK: What it answers

    private struct Square: Decodable {
        struct Properties: Decodable {
            var forecastHourly: URL
            var timeZone: String
        }

        var properties: Properties
    }

    private struct Hourly: Decodable {
        struct Properties: Decodable { var periods: [Period] }

        struct Period: Decodable {
            struct Amount: Decodable { var value: Double? }

            var startTime: Date
            var temperature: Double?
            var temperatureUnit: String?
            var probabilityOfPrecipitation: Amount?
            /// "8 mph" or "5 to 10 mph".
            var windSpeed: String?
            /// Its last part names the sky: ".../land/night/rain,100?size=small".
            var icon: String?

            var hour: Hour? {
                guard let temperature else { return nil }
                let miles = (windSpeed ?? "").split(whereSeparator: { !$0.isNumber }).compactMap { Double($0) }.max() ?? 0
                return Hour(start: startTime, celsius: temperatureUnit == "C" ? temperature : (temperature - 32) / 1.8,
                            wet: min(max((probabilityOfPrecipitation?.value ?? 0) / 100, 0), 1), wind: miles * 0.44704,
                            sky: USWeather.sky(icon ?? ""))
            }
        }

        var properties: Properties
    }

    private typealias Hour = Forecast.Hour

    /// An icon can name two: ".../day/rain,40/snow,60". The worse one counts.
    static func sky(_ icon: String) -> Forecast.Sky {
        let path = icon.split(separator: "?").first ?? ""
        let names = path.split(separator: "/").drop { $0 != "day" && $0 != "night" }.dropFirst()
        let all = names.map { part -> Forecast.Sky in
            switch part.split(separator: ",").first ?? "" {
            case "skc", "few", "hot", "cold": .clear
            case "sct": .someClouds
            case let name where name.hasPrefix("wind_"): .wind
            case "fog", "haze", "smoke", "dust": .fog
            case "rain", "rain_showers", "rain_showers_hi": .rain
            case "snow", "rain_snow", "blizzard": .snow
            case "sleet", "rain_sleet", "snow_sleet", "fzra", "rain_fzra", "snow_fzra": .ice
            case let name where name.hasPrefix("tsra") || ["tornado", "hurricane", "tropical_storm"].contains(name): .storm
            default: .cloudy
            }
        }
        let order = Forecast.Sky.allCases
        return all.max { order.firstIndex(of: $0)! < order.firstIndex(of: $1)! } ?? .cloudy
    }

    private struct Alerts: Decodable {
        struct Feature: Decodable { var properties: Properties }

        struct Properties: Decodable {
            var id: String
            var event: String
            var severity: String?
            var status: String?
            var effective: Date
            var onset: Date?
            var expires: Date
            var ends: Date?
            var description: String?
            var instruction: String?

            var warning: Forecast.Warning? {
                guard status ?? "Actual" == "Actual" else { return nil }
                let text = [description, instruction].compactMap(\.self).joined(separator: "\n\n")
                return Forecast.Warning(id: id, title: event, text: text, isSevere: ["Severe", "Extreme"].contains(severity ?? ""),
                                        from: onset ?? effective, until: ends ?? expires)
            }
        }

        var features: [Feature]
    }
}
