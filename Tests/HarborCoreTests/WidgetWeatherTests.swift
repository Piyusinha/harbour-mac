import XCTest
@testable import HarborCore

final class WidgetWeatherTests: XCTestCase {
    let sample = """
    {"latitude":37.77,"longitude":-122.42,"utc_offset_seconds":-28800,"timezone":"America/Los_Angeles",
     "current":{"time":"2026-12-04T19:15","interval":900,"temperature_2m":18.4,"apparent_temperature":17.1,"weather_code":2,"is_day":0},
     "hourly":{"time":["2026-12-04T18:00","2026-12-04T19:00","2026-12-04T20:00","2026-12-04T21:00","2026-12-04T22:00"],
               "temperature_2m":[19.0,18.0,17.2,null,14.9],"weather_code":[1,2,3,61,0],"is_day":[1,0,0,0,0]},
     "daily":{"time":["2026-12-04","2026-12-05"],"temperature_2m_max":[21.2,20.0],"temperature_2m_min":[12.1,11.0]}}
    """

    func testDecodesForecast() throws {
        let r = try OpenMeteo.decodeForecast(Data(sample.utf8), locationName: "San Francisco", unit: .celsius)
        XCTAssertEqual(r.temperature, 18.4)
        XCTAssertEqual(r.high, 21.2)
        XCTAssertEqual(r.low, 12.1)
        XCTAssertEqual(r.condition, .partlyCloudy)
        XCTAssertFalse(r.isDaylight)
        // Starts at the current hour, skips the null entry.
        XCTAssertEqual(r.hourly.map(\.temperature), [18.0, 17.2, 14.9])
        XCTAssertEqual(r.hourly.first?.condition, .partlyCloudy)
        // 19:00 at UTC-8 is 03:00 UTC next day.
        XCTAssertEqual(r.hourly.first?.date, ISO8601DateFormatter().date(from: "2026-12-05T03:00:00Z"))
    }

    func testInvalidResponseThrows() {
        XCTAssertThrowsError(try OpenMeteo.decodeForecast(Data("{}".utf8), locationName: "", unit: .celsius))
    }

    func testGeocoding() throws {
        let json = #"{"results":[{"name":"Paris","latitude":48.85,"longitude":2.35,"country":"France"}]}"#
        let g = try OpenMeteo.decodeGeocoding(Data(json.utf8))
        XCTAssertEqual(g.name, "Paris")
        XCTAssertEqual(g.coordinate.latitude, 48.85)
        XCTAssertThrowsError(try OpenMeteo.decodeGeocoding(Data("{}".utf8))) { XCTAssertEqual($0 as? OpenMeteo.DecodeError, .notFound) }
    }

    func testURLIncludesUnit() throws {
        let url = try XCTUnwrap(OpenMeteo.forecastURL(for: GeoCoordinate(latitude: 1, longitude: 2), unit: .fahrenheit))
        XCTAssertTrue(url.absoluteString.contains("temperature_unit=fahrenheit"))
        XCTAssertTrue(url.absoluteString.hasPrefix("https://api.open-meteo.com/v1/forecast"))
    }

    func testWMOMapping() {
        XCTAssertEqual(WeatherCode.condition(for: 0), .clear)
        XCTAssertEqual(WeatherCode.condition(for: 3), .cloudy)
        XCTAssertEqual(WeatherCode.condition(for: 45), .fog)
        XCTAssertEqual(WeatherCode.condition(for: 65), .heavyRain)
        XCTAssertEqual(WeatherCode.condition(for: 75), .heavySnow)
        XCTAssertEqual(WeatherCode.condition(for: 95), .thunderstorm)
        XCTAssertEqual(WeatherCode.condition(for: 99), .hail)
        XCTAssertEqual(WeatherCode.condition(for: 1234), .unknown)
    }

    func testSymbolsDayNight() {
        XCTAssertEqual(WeatherCondition.clear.symbolName(isDaylight: true), "sun.max.fill")
        XCTAssertEqual(WeatherCondition.clear.symbolName(isDaylight: false), "moon.stars.fill")
        XCTAssertEqual(WeatherCondition.mostlyClear.displayName(isDaylight: true), "Mostly Sunny")
        for c in WeatherCondition.allCases { XCTAssertFalse(c.symbolName(isDaylight: true).isEmpty) }
    }
}

final class WeatherProvidingDefaultsTests: XCTestCase {
    func testLocationCallPassesNilCityAndCityCallPassesCity() async throws {
        let fake = FakeWeatherService()
        _ = try await fake.currentWeather(unit: .celsius)
        XCTAssertNil(fake.lastCity)
        _ = try await fake.currentWeather(unit: .celsius, city: "Lisbon")
        XCTAssertEqual(fake.lastCity, "Lisbon")
    }
}
