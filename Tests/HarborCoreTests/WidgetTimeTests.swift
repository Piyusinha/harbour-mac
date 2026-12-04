import XCTest
@testable import HarborCore

final class WidgetTimeTests: XCTestCase {
    let utc = TimeZone(identifier: "UTC")!

    func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func testClockHands() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = utc
        let h = ClockHands(date: date("2026-12-04T15:30:00Z"), calendar: cal, timeZone: utc)
        XCTAssertEqual(h.hour, 105, accuracy: 1e-9)
        XCTAssertEqual(h.minute, 180, accuracy: 1e-9)
        XCTAssertEqual(h.second, 0, accuracy: 1e-9)
        let tokyo = TimeZone(identifier: "Asia/Tokyo")!
        XCTAssertEqual(ClockHands(date: date("2026-12-04T00:00:00Z"), calendar: cal, timeZone: tokyo).hour, 270, accuracy: 1e-9)
    }

    func testDigitalTime() {
        let d = date("2026-12-04T00:05:09Z")
        let t12 = DigitalTime(date: d, use24Hour: false, timeZone: utc)
        XCTAssertEqual(t12.hourMinute, "12:05"); XCTAssertEqual(t12.period, "AM"); XCTAssertEqual(t12.seconds, "09")
        let t24 = DigitalTime(date: date("2026-12-04T15:05:00Z"), use24Hour: true, timeZone: utc)
        XCTAssertEqual(t24.hourMinute, "15:05"); XCTAssertNil(t24.period)
    }

    func testWorldClockParsing() {
        let list = WorldClockCity.parseList("London=Europe/London, Nowhere=Mars/Base, Tokyo=Asia/Tokyo")
        XCTAssertEqual(list.map(\.name), ["London", "Tokyo"])
    }

    func testFocusTimerCycle() {
        let cfg = FocusTimerConfiguration(focusDuration: 100, shortBreakDuration: 10, longBreakDuration: 30, sessionsBeforeLongBreak: 2, autoStartBreaks: true, autoStartFocus: false)
        var t = FocusTimer(configuration: cfg)
        let t0 = date("2026-12-04T10:00:00Z")
        XCTAssertEqual(t.remaining(at: t0), 100)
        XCTAssertEqual(t.sessionNumber, 1)
        t.start(now: t0)
        XCTAssertEqual(t.remaining(at: t0 + 40), 60)
        t.pause(now: t0 + 40)
        XCTAssertEqual(t.remaining(at: t0 + 1000), 60)
        t.start(now: t0 + 50)
        XCTAssertTrue(t.tick(now: t0 + 100).isEmpty)
        let tr = t.tick(now: t0 + 111)
        XCTAssertEqual(tr, [.init(finished: .focus, next: .shortBreak, autoStarted: true)])
        XCTAssertEqual(t.phase, .shortBreak)
        // Break started when focus ended (t0+110), so 9 s remain at t0+111.
        XCTAssertEqual(t.remaining(at: t0 + 111), 9, accuracy: 1e-9)
        _ = t.tick(now: t0 + 121)
        XCTAssertEqual(t.phase, .focus)
        XCTAssertFalse(t.isRunning)                 // autoStartFocus = false
        XCTAssertEqual(t.sessionNumber, 2)
        t.start(now: t0 + 200)
        _ = t.tick(now: t0 + 300)
        XCTAssertEqual(t.phase, .longBreak)
        XCTAssertEqual(t.totalCompleted, 2)
        _ = t.tick(now: t0 + 330)
        XCTAssertEqual(t.phase, .focus)
        XCTAssertEqual(t.completedInCycle, 0)
    }

    func testFocusSkipDoesNotCount() {
        var t = FocusTimer()
        let now = date("2026-12-04T10:00:00Z")
        t.start(now: now)
        t.skip(now: now + 5)
        XCTAssertEqual(t.phase, .shortBreak)
        XCTAssertEqual(t.totalCompleted, 0)
        t.reset()
        XCTAssertEqual(t.phase, .focus)
        XCTAssertFalse(t.isRunning)
    }

    func testFocusFraction() {
        var t = FocusTimer(configuration: .init(focusDuration: 100))
        let now = date("2026-12-04T10:00:00Z")
        t.start(now: now)
        XCTAssertEqual(t.fractionRemaining(at: now + 25), 0.75, accuracy: 1e-9)
        t.toggle(now: now + 25)
        XCTAssertFalse(t.isRunning)
    }

    func testCalendarTile() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = utc
        let now = date("2026-12-03T13:45:00Z") // Thursday
        let events = [
            CalendarEvent(id: "a", title: "Past", start: now - 7200, end: now - 3600),
            CalendarEvent(id: "b", title: "Design review", start: now + 15 * 60, end: now + 3600),
            CalendarEvent(id: "c", title: "Holiday", start: cal.startOfDay(for: now), end: cal.startOfDay(for: now) + 86400, isAllDay: true),
            CalendarEvent(id: "d", title: "Standup", start: now - 300, end: now + 600),
            CalendarEvent(id: "e", title: "Tomorrow", start: now + 86400, end: now + 90000),
        ]
        let m = CalendarTileModel(now: now, events: events, calendar: cal)
        XCTAssertEqual(m.weekdayShort, "THU")
        XCTAssertEqual(m.dayNumber, 3)
        XCTAssertEqual(m.monthName, "December")
        XCTAssertEqual(m.upcoming.map(\.id), ["d", "b", "c"])
        XCTAssertEqual(m.week.count, 7)
        XCTAssertEqual(m.week.filter(\.isToday).count, 1)
        XCTAssertEqual(m.week[4].isToday, true)
        XCTAssertEqual(CalendarTileModel.relativeText(for: events[3], now: now), "Now")
        XCTAssertEqual(CalendarTileModel.relativeText(for: events[1], now: now), "in 15 min")
        XCTAssertEqual(CalendarTileModel.relativeText(for: events[2], now: now), "All day")
        XCTAssertEqual(CalendarTileModel.relativeText(for: CalendarEvent(id: "x", title: "", start: now + 3600, end: now + 7200), now: now), "in 1 hr")
        XCTAssertEqual(CalendarTileModel.relativeText(for: CalendarEvent(id: "y", title: "", start: now + 3 * 3600, end: now + 4 * 3600), now: now, timeZone: utc), "4:45 PM")
    }
}
