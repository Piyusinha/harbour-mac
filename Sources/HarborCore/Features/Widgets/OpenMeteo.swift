import Foundation

/// Decoding for the Open-Meteo forecast API (https://open-meteo.com/en/docs),
/// free and keyless. Request built by `OpenMeteo.forecastURL`.
public enum OpenMeteo {
    public static func forecastURL(for c: GeoCoordinate, unit: TemperatureUnit, hours: Int = 6) -> URL? {
        var comps = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        comps?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", c.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", c.longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "forecast_days", value: "2"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "temperature_unit", value: unit == .celsius ? "celsius" : "fahrenheit"),
        ]
        return comps?.url
    }

    /// Geocoding search for a city name (used when location is unavailable).
    public static func geocodingURL(city: String) -> URL? {
        var comps = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        comps?.queryItems = [URLQueryItem(name: "name", value: city), URLQueryItem(name: "count", value: "1"), URLQueryItem(name: "format", value: "json")]
        return comps?.url
    }

    struct ForecastResponse: Decodable {
        struct Current: Decodable {
            let time: String
            let temperature_2m: Double
            let apparent_temperature: Double?
            let weather_code: Int
            let is_day: Int?
        }
        struct Hourly: Decodable {
            let time: [String]
            let temperature_2m: [Double?]
            let weather_code: [Int?]
            /// 1 = day, 0 = night. Tolerant: a missing, null, mistyped or short
            /// array leaves the hour's `isDaylight` nil instead of failing the forecast.
            let is_day: [Int?]?

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                time = try c.decode([String].self, forKey: .time)
                temperature_2m = try c.decode([Double?].self, forKey: .temperature_2m)
                weather_code = try c.decode([Int?].self, forKey: .weather_code)
                if let ints = try? c.decodeIfPresent([Int?].self, forKey: .is_day) {
                    is_day = ints
                } else if let doubles = try? c.decodeIfPresent([Double?].self, forKey: .is_day) {
                    is_day = doubles.map { $0.map { Int($0) } }
                } else if let bools = try? c.decodeIfPresent([Bool?].self, forKey: .is_day) {
                    is_day = bools.map { $0.map { $0 ? 1 : 0 } }
                } else {
                    is_day = nil
                }
            }
            private enum CodingKeys: String, CodingKey { case time, temperature_2m, weather_code, is_day }
        }
        struct Daily: Decodable {
            let temperature_2m_max: [Double?]
            let temperature_2m_min: [Double?]
        }
        let utc_offset_seconds: Int?
        let current: Current
        let hourly: Hourly?
        let daily: Daily?
    }

    struct GeocodingResponse: Decodable {
        struct Result: Decodable { let name: String; let latitude: Double; let longitude: Double; let country: String? }
        let results: [Result]?
    }

    public enum DecodeError: Error, Equatable { case invalidResponse, notFound }

    /// Decodes a forecast response into a `WeatherReport` with up to `hourCount`
    /// hourly entries starting at the current hour.
    public static func decodeForecast(_ data: Data, locationName: String, unit: TemperatureUnit, hourCount: Int = 5, fetchedAt: Date = Date()) throws -> WeatherReport {
        let r: ForecastResponse
        do { r = try JSONDecoder().decode(ForecastResponse.self, from: data) } catch { throw DecodeError.invalidResponse }
        let offset = r.utc_offset_seconds ?? 0
        let isDay = (r.current.is_day ?? 1) == 1
        var hours: [WeatherReport.Hour] = []
        if let h = r.hourly {
            let currentHour = String(r.current.time.prefix(13)) // "2026-12-04T19"
            let start = h.time.firstIndex { $0.hasPrefix(currentHour) } ?? 0
            var i = start
            while i < h.time.count && hours.count < hourCount {
                if let t = h.temperature_2m[safe: i] ?? nil, let code = h.weather_code[safe: i] ?? nil,
                   let date = parseLocalTime(h.time[i], utcOffset: offset) {
                    let day: Bool? = (h.is_day?[safe: i] ?? nil).map { $0 != 0 }
                    hours.append(.init(date: date, temperature: t, condition: WeatherCode.condition(for: code), isDaylight: day))
                }
                i += 1
            }
        }
        let high = r.daily?.temperature_2m_max.first.flatMap { $0 } ?? r.current.temperature_2m
        let low = r.daily?.temperature_2m_min.first.flatMap { $0 } ?? r.current.temperature_2m
        return WeatherReport(locationName: locationName, temperature: r.current.temperature_2m, apparentTemperature: r.current.apparent_temperature,
                             high: high, low: low, condition: WeatherCode.condition(for: r.current.weather_code), isDaylight: isDay,
                             hourly: hours, unit: unit, fetchedAt: fetchedAt)
    }

    public static func decodeGeocoding(_ data: Data) throws -> (name: String, coordinate: GeoCoordinate) {
        guard let r = try? JSONDecoder().decode(GeocodingResponse.self, from: data) else { throw DecodeError.invalidResponse }
        guard let first = r.results?.first else { throw DecodeError.notFound }
        return (first.name, GeoCoordinate(latitude: first.latitude, longitude: first.longitude))
    }

    /// Open-Meteo returns local times like "2026-12-04T19:00" when timezone=auto.
    static func parseLocalTime(_ s: String, utcOffset: Int) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: utcOffset)
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return f.date(from: s)
    }
}

/// WMO weather interpretation codes (WW) as used by Open-Meteo.
public enum WeatherCode {
    public static func condition(for code: Int) -> WeatherCondition {
        switch code {
        case 0: return .clear
        case 1: return .mostlyClear
        case 2: return .partlyCloudy
        case 3: return .cloudy
        case 45, 48: return .fog
        case 51, 53, 55: return .drizzle
        case 56, 57, 66, 67: return .freezingRain
        case 61, 63, 80, 81: return .rain
        case 65, 82: return .heavyRain
        case 71, 73, 77, 85: return .snow
        case 75, 86: return .heavySnow
        case 95: return .thunderstorm
        case 96, 99: return .hail
        default: return .unknown
        }
    }
}

public extension WeatherCondition {
    /// SF Symbol name (multicolor-capable) for the condition.
    func symbolName(isDaylight: Bool) -> String {
        switch self {
        case .clear: return isDaylight ? "sun.max.fill" : "moon.stars.fill"
        case .mostlyClear: return isDaylight ? "sun.max.fill" : "moon.fill"
        case .partlyCloudy: return isDaylight ? "cloud.sun.fill" : "cloud.moon.fill"
        case .cloudy: return "cloud.fill"
        case .fog: return "cloud.fog.fill"
        case .drizzle: return "cloud.drizzle.fill"
        case .rain: return isDaylight ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case .heavyRain: return "cloud.heavyrain.fill"
        case .freezingRain: return "cloud.sleet.fill"
        case .snow: return "cloud.snow.fill"
        case .heavySnow: return "snowflake"
        case .sleet: return "cloud.sleet.fill"
        case .thunderstorm: return "cloud.bolt.rain.fill"
        case .hail: return "cloud.hail.fill"
        case .unknown: return "questionmark.circle"
        }
    }

    var displayName: String {
        switch self {
        case .clear: return "Clear"
        case .mostlyClear: return "Mostly Clear"
        case .partlyCloudy: return "Partly Cloudy"
        case .cloudy: return "Cloudy"
        case .fog: return "Fog"
        case .drizzle: return "Drizzle"
        case .rain: return "Rain"
        case .heavyRain: return "Heavy Rain"
        case .freezingRain: return "Freezing Rain"
        case .snow: return "Snow"
        case .heavySnow: return "Heavy Snow"
        case .sleet: return "Sleet"
        case .thunderstorm: return "Thunderstorms"
        case .hail: return "Hail"
        case .unknown: return "—"
        }
    }

    /// Display name that reads naturally by day/night ("Mostly Sunny").
    func displayName(isDaylight: Bool) -> String {
        switch self {
        case .clear: return isDaylight ? "Sunny" : "Clear"
        case .mostlyClear: return isDaylight ? "Mostly Sunny" : "Mostly Clear"
        default: return displayName
        }
    }
}

fileprivate extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
