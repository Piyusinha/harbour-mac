import XCTest
@testable import HarborCore

final class WidgetSpokenSummaryTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    func testSpokenDuration() {
        XCTAssertEqual(WidgetSpokenSummary.spokenDuration(0), "0 seconds")
        XCTAssertEqual(WidgetSpokenSummary.spokenDuration(-3), "0 seconds")
        XCTAssertEqual(WidgetSpokenSummary.spokenDuration(1), "1 second")
        XCTAssertEqual(WidgetSpokenSummary.spokenDuration(750), "12 minutes 30 seconds")
        XCTAssertEqual(WidgetSpokenSummary.spokenDuration(60), "1 minute")
        XCTAssertEqual(WidgetSpokenSummary.spokenDuration(3725), "1 hour 2 minutes")
        XCTAssertEqual(WidgetSpokenSummary.spokenDuration(.infinity), "0 seconds")
    }

    func testClock() {
        let utc = TimeZone(identifier: "UTC")!
        let time = DigitalTime(date: t0, use24Hour: false, timeZone: utc) // 22:13:20 UTC
        let s = WidgetSpokenSummary.clock(time: time, dateText: "Tuesday, November 14",
                                          worldClocks: [("London", "22:13"), ("Tokyo", "07:13")])
        XCTAssertEqual(s.label, "Clock")
        XCTAssertEqual(s.value, "10:13 PM, Tuesday, November 14; London 22:13, Tokyo 07:13")
        let h24 = WidgetSpokenSummary.clock(name: "Digital Clock", time: DigitalTime(date: t0, use24Hour: true, timeZone: utc))
        XCTAssertEqual(h24.value, "22:13")
    }

    func testNowPlaying() {
        let playing = NowPlayingInfo(title: "Midnight City", artist: "M83", duration: 243, elapsed: 83,
                                     elapsedTimestamp: t0, isPlaying: true)
        let s = WidgetSpokenSummary.nowPlaying(playing, at: t0)
        XCTAssertEqual(s.label, "Now Playing")
        XCTAssertEqual(s.value, "Midnight City by M83, playing, 1 minute 23 seconds of 4 minutes 3 seconds")
        var paused = playing; paused.isPlaying = false; paused.artist = ""; paused.album = "Hurry Up"
        XCTAssertEqual(WidgetSpokenSummary.nowPlaying(paused, at: t0.addingTimeInterval(10)).value,
                       "Midnight City by Hurry Up, paused, 1 minute 23 seconds of 4 minutes 3 seconds")
        XCTAssertEqual(WidgetSpokenSummary.nowPlaying(nil, at: t0).value, "nothing playing")
        XCTAssertEqual(WidgetSpokenSummary.nowPlaying(nil, at: t0, isLoading: true).value, "loading")
        XCTAssertEqual(WidgetSpokenSummary.nowPlaying(playing, at: t0, isAvailable: false).value, "needs permission")
    }

    func testCalendar() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 9))!
        let standup = CalendarEvent(id: "a", title: "Standup", start: now.addingTimeInterval(15 * 60), end: now.addingTimeInterval(30 * 60))
        let lunch = CalendarEvent(id: "b", title: "Lunch", start: now.addingTimeInterval(3 * 3600), end: now.addingTimeInterval(4 * 3600))
        let tile = CalendarTileModel(now: now, events: [lunch, standup], calendar: cal)
        let s = WidgetSpokenSummary.calendar(tile, now: now, canReadEvents: true, timeZone: cal.timeZone)
        XCTAssertEqual(s.label, "Calendar")
        XCTAssertEqual(s.value, "Thursday, December 3. Next: Standup, in 15 min. 1 more event today")
        let empty = CalendarTileModel(now: now, events: [], calendar: cal)
        XCTAssertEqual(WidgetSpokenSummary.calendar(empty, now: now, canReadEvents: true).value, "Thursday, December 3. No more events today")
        XCTAssertEqual(WidgetSpokenSummary.calendar(empty, now: now, canReadEvents: false).value,
                       "Thursday, December 3. Events need calendar access")
    }

    func testWeather() {
        let r = WeatherReport(locationName: "San Francisco", temperature: 18.4, high: 21, low: 11.6, condition: .clear, isDaylight: true,
                              hourly: [.init(date: t0, temperature: 18, condition: .clear),
                                       .init(date: t0.addingTimeInterval(3600), temperature: 17, condition: .cloudy),
                                       .init(date: t0.addingTimeInterval(7200), temperature: 15, condition: .rain)])
        XCTAssertEqual(WidgetSpokenSummary.weather(r).value, "San Francisco, 18°, Sunny, high 21°, low 12°")
        XCTAssertEqual(WidgetSpokenSummary.weather(r, hours: 4).value, "San Francisco, 18°, Sunny, high 21°, low 12°. Next hours: 17°, 15°")
        XCTAssertEqual(WidgetSpokenSummary.weather(nil).value, "loading")
        XCTAssertEqual(WidgetSpokenSummary.weather(nil, errorMessage: "Offline").value, "Offline")
    }

    func testStats() {
        let s = SystemSnapshot(cpuUsage: 0.16, perCoreUsage: [0, 0, 0, 0], memoryUsed: 8_200_000_000, memoryTotal: 16_000_000_000,
                               diskUsed: 400, diskTotal: 1000, networkInBytesPerSec: 1_200_000, networkOutBytesPerSec: 80_000,
                               cpuTemperature: 47)
        XCTAssertEqual(WidgetSpokenSummary.stats(s).value,
                       "CPU 16%, memory 51%, 8.2 GB of 16 GB, disk 40% full, temperature 47°C, network down 1.2 MB/s, up 80 KB/s")
        XCTAssertEqual(WidgetSpokenSummary.stats(s, metric: "cpu").value, "CPU 16%, 4 cores")
        var noSensor = s; noSensor.cpuTemperature = nil
        XCTAssertEqual(WidgetSpokenSummary.stats(noSensor, metric: "temperature", unit: .fahrenheit).value, "temperature unavailable")
        XCTAssertEqual(WidgetSpokenSummary.stats(s, metric: "temperature", unit: .fahrenheit).value, "temperature 117°F")
        XCTAssertEqual(WidgetSpokenSummary.stats(nil).value, "loading")
    }

    func testFocusTimer() {
        var timer = FocusTimer()
        XCTAssertEqual(WidgetSpokenSummary.focusTimer(timer, now: t0).value, "Focus, ready, 25 minutes left, session 1 of 4")
        timer.start(now: t0)
        XCTAssertEqual(WidgetSpokenSummary.focusTimer(timer, now: t0.addingTimeInterval(750)).value,
                       "Focus, running, 12 minutes 30 seconds left, session 1 of 4")
        timer.pause(now: t0.addingTimeInterval(60))
        XCTAssertEqual(WidgetSpokenSummary.focusTimer(timer, now: t0.addingTimeInterval(500)).value,
                       "Focus, paused, 24 minutes left, session 1 of 4")
        XCTAssertEqual(WidgetSpokenSummary.focusTimer(timer, now: t0).label, "Focus Timer")
    }

    func testPet() {
        var state = PetState(name: "Pinch", now: t0)
        state.snacks = 1
        XCTAssertEqual(WidgetSpokenSummary.pet(state).label, "Pinch, pixel pet")
        XCTAssertEqual(WidgetSpokenSummary.pet(state).value, "Happy, 1 snack")
        state.mood = .dancing; state.activity = .dance; state.snacks = 3
        XCTAssertEqual(WidgetSpokenSummary.pet(state).value, "Dancing, 3 snacks")
        state.mood = .stressed; state.activity = .sweat; state.hunger = 0.9
        XCTAssertEqual(WidgetSpokenSummary.pet(state).value, "Busy, sweating, your Mac is busy, hungry, 3 snacks")
    }

    func testImage() {
        XCTAssertEqual(WidgetSpokenSummary.image(fileName: nil, frameCount: 0, isAnimating: false, reduceMotion: false).value, "no image chosen")
        XCTAssertEqual(WidgetSpokenSummary.image(fileName: "cat.gif", frameCount: 12, isAnimating: true, reduceMotion: false).value, "cat.gif, animated")
        XCTAssertEqual(WidgetSpokenSummary.image(fileName: "cat.gif", frameCount: 12, isAnimating: false, reduceMotion: true).value,
                       "cat.gif, animation paused for Reduce Motion")
        XCTAssertEqual(WidgetSpokenSummary.image(fileName: "a.png", frameCount: 1, isAnimating: false, reduceMotion: false).value, "a.png, still image")
        XCTAssertEqual(WidgetSpokenSummary.image(fileName: "a.png", frameCount: 0, isAnimating: false, reduceMotion: false, error: "Couldn't open a.png").value,
                       "Couldn't open a.png")
    }
}

final class WidgetToneTextContrastTests: XCTestCase {
    private let red = RGBAColor(hex: "#FF3B30")!
    private let orange = RGBAColor(hex: "#FF9500")!

    func testLegibleTextLeavesPassingColoursAlone() {
        XCTAssertEqual(ContrastMath.legibleText(.black, on: [[.white]]), .black)
    }

    func testAccentLabelsPassOnEveryTone() {
        for tone in WidgetTone.allCases {
            for accent in RGBAColor.tintSwatches {
                for colour in [red, orange] {
                    let text = WidgetToneLegibility.accentText(colour, tone: tone, accent: accent)
                    for bg in WidgetToneLegibility.backgrounds(tone: tone, accent: accent) {
                        XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: text, layers: bg), 4.5,
                                                    "\(tone) \(accent.hexString) \(colour.hexString)")
                    }
                }
            }
        }
    }

    func testToneTextColoursPassOnEveryToneSurface() {
        for tone in WidgetTone.allCases {
            for accent in RGBAColor.tintSwatches {
                for bg in WidgetToneLegibility.backgrounds(tone: tone, accent: accent) {
                    for text in WidgetToneLegibility.texts(tone: tone) {
                        XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: text, layers: bg), 4.5,
                                                    "\(tone) \(accent.hexString) \(text.hexString)")
                    }
                }
            }
        }
    }

    func testRedIsDarkenedOnLightAndLightenedOnDark() {
        // As designed, #FF3B30 is about 3.5:1 on white: it must change, and stay red-ish.
        let onLight = WidgetToneLegibility.accentText(red, tone: .light, accent: .systemBlue)
        XCTAssertLessThan(onLight.luminance, red.luminance)
        XCTAssertGreaterThan(onLight.red, onLight.green * 2)
        let onDark = WidgetToneLegibility.accentText(red, tone: .dark, accent: .systemBlue)
        XCTAssertGreaterThan(onDark.luminance, red.luminance)
    }

    func testWeatherDaySkyIsDarkenedAndNightSkyKept() {
        let dayTop = RGBAColor(red: 0.184, green: 0.549, blue: 1), dayBottom = RGBAColor(red: 0.525, green: 0.765, blue: 1)
        let day = WidgetToneLegibility.weatherSky(top: dayTop, bottom: dayBottom)
        for stop in [day.top, day.bottom] {
            XCTAssertGreaterThanOrEqual(ContrastMath.ratio(.white, stop), 4.5)
            XCTAssertGreaterThanOrEqual(ContrastMath.worstCaseRatio(text: RGBAColor.white.withAlpha(0.85), layers: [stop]), 4.5)
        }
        let nightTop = RGBAColor(red: 0.055, green: 0.102, blue: 0.243), nightBottom = RGBAColor(red: 0.169, green: 0.247, blue: 0.494)
        let night = WidgetToneLegibility.weatherSky(top: nightTop, bottom: nightBottom)
        XCTAssertEqual(night.top, nightTop)
        XCTAssertEqual(night.bottom, nightBottom)
    }

    func testTodayCircleRedPassesWithWhiteText() {
        XCTAssertGreaterThanOrEqual(ContrastMath.ratio(.white, ContrastMath.legibleFill(red)), 4.5)
    }
}
