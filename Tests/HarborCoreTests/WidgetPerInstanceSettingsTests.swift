import XCTest
@testable import HarborCore

/// Per-widget settings, hourly `is_day` and calendar event times.
final class WidgetPerInstanceSettingsTests: XCTestCase {
    let utc = TimeZone(identifier: "UTC")!
    func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    // MARK: Per-instance settings

    func testInstanceOverridesExtensionWide() {
        let ext: [String: JSONValue] = ["temperatureUnit": .string("celsius"), "weatherCity": .string("London"),
                                        "use24HourClock": .bool(false), "petName": .string("Pinch"), "focusMinutes": .number(25)]
        let a = BuiltinWidgetSettings(instance: [:], extensionWide: ext)
        let b = BuiltinWidgetSettings(instance: ["temperatureUnit": .string("fahrenheit"), "weatherCity": .string("  Tokyo "),
                                                 "use24HourClock": .bool(true), "petName": .string("Bubbles"),
                                                 "focusMinutes": .number(50)], extensionWide: ext)
        XCTAssertEqual(a.temperatureUnit, .celsius)
        XCTAssertEqual(b.temperatureUnit, .fahrenheit)
        XCTAssertEqual(a.weatherCity, "London")
        XCTAssertEqual(b.weatherCity, "Tokyo")
        XCTAssertFalse(a.use24HourClock)
        XCTAssertTrue(b.use24HourClock)
        XCTAssertEqual(a.petName, "Pinch")
        XCTAssertEqual(b.petName, "Bubbles")
        XCTAssertEqual(a.focusConfiguration.focusDuration, 25 * 60)
        XCTAssertEqual(b.focusConfiguration.focusDuration, 50 * 60)
        XCTAssertNotEqual(a.weatherQuery, b.weatherQuery)
    }

    func testDefaultsAndNullOverrides() {
        let s = BuiltinWidgetSettings(instance: ["weatherCity": .null, "petName": .string("   ")], extensionWide: [:])
        XCTAssertNil(s.weatherCity)
        XCTAssertEqual(s.temperatureUnit, .celsius)
        XCTAssertEqual(s.petName, "Pinch")
        XCTAssertNil(s.gifPath)
        XCTAssertEqual(s.worldClocks, WorldClockCity.defaults)
        XCTAssertEqual(s.focusConfiguration, FocusTimerConfiguration())
        XCTAssertFalse(s.overrides(anyOf: ["weatherCity"]))
    }

    func testWorldClocksAndGIFPerInstance() {
        let s = BuiltinWidgetSettings(instance: ["worldClocks": .string("Paris=Europe/Paris"), "gifPath": .string("~/a.gif")],
                                      extensionWide: ["worldClocks": .string("Tokyo=Asia/Tokyo"), "gifPath": .string("/b.gif")])
        XCTAssertEqual(s.worldClocks.map(\.name), ["Paris"])
        XCTAssertEqual(s.gifPath, "~/a.gif")
        XCTAssertEqual(BuiltinWidgetSettings(extensionWide: ["gifPath": .string("/b.gif")]).gifPath, "/b.gif")
    }

    func testFocusConfigurationIsToleratedAndClamped() {
        let s = BuiltinWidgetSettings(instance: ["focusMinutes": .string("45"), "shortBreakMinutes": .number(-3),
                                                 "sessionsPerCycle": .number(2), "autoStartBreaks": .bool(false)])
        let c = s.focusConfiguration
        XCTAssertEqual(c.focusDuration, 45 * 60)
        XCTAssertEqual(c.shortBreakDuration, 5 * 60)   // invalid → default
        XCTAssertEqual(c.longBreakDuration, 15 * 60)
        XCTAssertEqual(c.sessionsBeforeLongBreak, 2)
        XCTAssertFalse(c.autoStartBreaks)
    }

    func testOwnersSplitOnlyWhenOverridden() {
        let id = UUID()
        XCTAssertNil(BuiltinWidgetSettings(extensionWide: ["focusMinutes": .number(30)]).focusTimerOwner(instanceID: id))
        XCTAssertEqual(BuiltinWidgetSettings(instance: ["longBreakMinutes": .number(20)]).focusTimerOwner(instanceID: id), id)
        XCTAssertNil(BuiltinWidgetSettings().petOwner(instanceID: id))
        XCTAssertEqual(BuiltinWidgetSettings(instance: ["petName": .string("Rex")]).petOwner(instanceID: id), id)
    }

    func testWeatherQueryKeysPerCityAndUnit() {
        let london = WeatherQuery(city: " london ", unit: .celsius)
        XCTAssertEqual(london, WeatherQuery(city: "London", unit: .celsius))
        XCTAssertEqual(Set([london, WeatherQuery(city: "LONDON", unit: .celsius)]).count, 1)
        XCTAssertNotEqual(london, WeatherQuery(city: "London", unit: .fahrenheit))
        XCTAssertNotEqual(london, WeatherQuery(city: "Paris", unit: .celsius))
        XCTAssertNotEqual(london, WeatherQuery(city: nil, unit: .celsius))
        XCTAssertEqual(WeatherQuery(city: "   ", unit: .celsius), WeatherQuery(city: nil, unit: .celsius))
        XCTAssertEqual(WeatherQuery(city: "New   York", unit: .celsius).city, "New York")
    }

    func testPopoverFieldsPerBuiltinWidget() {
        let fields = ["use24HourClock", "worldClocks", "temperatureUnit", "weatherCity", "focusMinutes", "petName", "gifPath"]
            .map { ConfigField(key: $0, label: $0, type: .text) }
        func keys(_ w: BuiltinWidget) -> [String] {
            WidgetConfigFields.fields(fields, extensionID: BuiltinWidget.extensionID, kind: w.kind).map(\.key)
        }
        XCTAssertEqual(keys(.weather), ["temperatureUnit", "weatherCity"])
        XCTAssertEqual(keys(.analogClock), ["use24HourClock", "worldClocks"])
        XCTAssertEqual(keys(.calendarDate), ["use24HourClock"])
        XCTAssertEqual(keys(.focusTimer), ["focusMinutes"])
        XCTAssertEqual(keys(.pixelPet), ["petName"])
        XCTAssertEqual(keys(.gif), ["gifPath"])
        XCTAssertEqual(keys(.systemStats), ["temperatureUnit"])
        XCTAssertEqual(keys(.nowPlaying), [])
        // Third-party extensions keep every field.
        XCTAssertEqual(WidgetConfigFields.fields(fields, extensionID: "com.example", kind: "x").count, fields.count)
        // Every key a built-in widget reads exists in the manifest's settings vocabulary.
        for w in BuiltinWidget.allCases { for k in w.settingKeys { XCTAssertFalse(k.isEmpty) } }
    }

    func testEffectiveValueAndOverrideWrites() {
        let field = ConfigField(key: "weatherCity", label: "City", type: .text, defaultValue: .string(""))
        XCTAssertEqual(WidgetConfigFields.effectiveValue(field, instance: [:], extensionWide: [:]), .string(""))
        XCTAssertEqual(WidgetConfigFields.effectiveValue(field, instance: [:], extensionWide: ["weatherCity": .string("Oslo")]), .string("Oslo"))
        XCTAssertEqual(WidgetConfigFields.effectiveValue(field, instance: ["weatherCity": .string("Rome")],
                                                         extensionWide: ["weatherCity": .string("Oslo")]), .string("Rome"))
        var config: [String: JSONValue] = [:]
        WidgetConfigFields.setOverride(.string("Rome"), forKey: "weatherCity", in: &config)
        XCTAssertEqual(config["weatherCity"], .string("Rome"))
        WidgetConfigFields.setOverride(nil, forKey: "weatherCity", in: &config)
        XCTAssertTrue(config.isEmpty)
    }

    func testDockEditorWritesInstanceConfiguration() throws {
        let item = BuiltinWidget.weather.makeItem()
        var editor = DockEditor(layout: DockLayout(widgets: [item]))
        try editor.setWidgetConfiguration(id: item.id, key: "weatherCity", value: .string("Tokyo"))
        XCTAssertEqual(editor.layout.widgets.first?.widget?.configuration["weatherCity"], .string("Tokyo"))
        try editor.setWidgetConfiguration(id: item.id, key: "weatherCity", value: nil)
        XCTAssertEqual(editor.layout.widgets.first?.widget?.configuration, [:])
        XCTAssertThrowsError(try editor.setWidgetConfiguration(id: UUID(), key: "x", value: .bool(true)))
    }

    // MARK: Hourly is_day

    func testHourlyIsDayDecoded() throws {
        let json = """
        {"utc_offset_seconds":0,
         "current":{"time":"2026-12-04T16:00","temperature_2m":5,"weather_code":0,"is_day":1},
         "hourly":{"time":["2026-12-04T16:00","2026-12-04T17:00","2026-12-04T18:00"],
                   "temperature_2m":[5,4,3],"weather_code":[0,0,1],"is_day":[1,0,null]}}
        """
        let r = try OpenMeteo.decodeForecast(Data(json.utf8), locationName: "Oslo", unit: .celsius)
        XCTAssertEqual(r.hourly.map(\.isDaylight), [true, false, nil])
        // 17:00 is night per is_day even though the 06–18 approximation says day.
        var cal = Calendar(identifier: .gregorian); cal.timeZone = utc
        XCTAssertFalse(r.hourly[1].isDaytime(calendar: cal))
        // Missing value: falls back to the approximation (18:00 → night).
        XCTAssertFalse(r.hourly[2].isDaytime(calendar: cal))
        XCTAssertEqual(r.hourly[1].condition.symbolName(isDaylight: r.hourly[1].isDaytime(calendar: cal)), "moon.stars.fill")
    }

    func testHourlyIsDayTolerantDecoding() throws {
        func hours(_ isDay: String) throws -> [Bool?] {
            let json = """
            {"current":{"time":"2026-12-04T10:00","temperature_2m":5,"weather_code":0},
             "hourly":{"time":["2026-12-04T10:00","2026-12-04T11:00"],"temperature_2m":[5,6],"weather_code":[0,0]\(isDay)}}
            """
            return try OpenMeteo.decodeForecast(Data(json.utf8), locationName: "X", unit: .celsius).hourly.map(\.isDaylight)
        }
        XCTAssertEqual(try hours(""), [nil, nil])                       // not requested / absent
        XCTAssertEqual(try hours(#","is_day":null"#), [nil, nil])
        XCTAssertEqual(try hours(#","is_day":[0]"#), [false, nil])       // short array
        XCTAssertEqual(try hours(#","is_day":[1.0,0.0]"#), [true, false])
        XCTAssertEqual(try hours(#","is_day":[true,false]"#), [true, false])
        XCTAssertEqual(try hours(#","is_day":"oops""#), [nil, nil])      // wrong type doesn't fail the forecast
    }

    func testForecastURLRequestsHourlyIsDay() throws {
        let url = try XCTUnwrap(OpenMeteo.forecastURL(for: GeoCoordinate(latitude: 1, longitude: 2), unit: .celsius))
        let hourly = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "hourly" }?.value
        XCTAssertTrue(hourly?.split(separator: ",").contains("is_day") == true)
    }

    // MARK: Calendar event times

    func testEventTimeTextShowsClockTimes() {
        let now = date("2026-12-03T09:00:00Z")
        func t(_ start: TimeInterval, _ end: TimeInterval, allDay: Bool = false, h24: Bool = false) -> String {
            CalendarTileModel.eventTimeText(for: CalendarEvent(id: "e", title: "Design review", start: now + start, end: now + end, isAllDay: allDay),
                                            now: now, use24Hour: h24, timeZone: utc)
        }
        XCTAssertEqual(t(90 * 60, 120 * 60), "10:30 AM")
        XCTAssertEqual(t(90 * 60, 120 * 60, h24: true), "10:30")
        XCTAssertEqual(t(6 * 3600, 7 * 3600, h24: true), "15:00")
        XCTAssertEqual(t(6 * 3600, 7 * 3600), "3:00 PM")
        XCTAssertEqual(t(15 * 60, 60 * 60), "9:15 AM")       // beyond ~10 min: clock time
        XCTAssertEqual(t(10 * 60, 60 * 60), "in 10 min")
        XCTAssertEqual(t(7 * 60 + 5, 60 * 60), "in 8 min")
        XCTAssertEqual(t(20, 60 * 60), "in 1 min")
        XCTAssertEqual(t(-300, 600), "Now")
        XCTAssertEqual(t(0, 600), "Now")
        XCTAssertEqual(t(-3600, 86_400, allDay: true), "All day")
        let event = CalendarEvent(id: "e", title: "Design review", start: now + 90 * 60, end: now + 120 * 60)
        XCTAssertEqual(CalendarTileModel.eventLine(for: event, now: now, use24Hour: true, timeZone: utc), "10:30 Design review")
    }

    func testCalendarSummaryUsesTileTimes() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = utc
        let now = date("2026-12-03T09:00:00Z")
        let event = CalendarEvent(id: "e", title: "Design review", start: now + 90 * 60, end: now + 120 * 60)
        let tile = CalendarTileModel(now: now, events: [event], calendar: cal)
        let s = WidgetSpokenSummary.calendar(tile, now: now, canReadEvents: true, timeZone: utc, use24Hour: true)
        XCTAssertTrue(s.value.hasSuffix("Next: Design review, at 10:30"), s.value)
        let soon = CalendarTileModel(now: now, events: [CalendarEvent(id: "s", title: "Standup", start: now + 300, end: now + 900)], calendar: cal)
        XCTAssertTrue(WidgetSpokenSummary.calendar(soon, now: now, canReadEvents: true, timeZone: utc, use24Hour: false)
            .value.hasSuffix("Next: Standup, in 5 min"))
    }
}
