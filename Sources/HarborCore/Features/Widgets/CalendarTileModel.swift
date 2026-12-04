import Foundation

/// Display model for the calendar date tile (pure; injected `now`/calendar).
public struct CalendarTileModel: Equatable, Sendable {
    public struct WeekDay: Equatable, Sendable {
        public var initial: String
        public var dayNumber: Int
        public var isToday: Bool
    }

    public var weekdayShort: String   // "THU"
    public var weekdayLong: String    // "Thursday"
    public var dayNumber: Int
    public var monthName: String      // "December"
    /// Upcoming (or in-progress) events today, soonest first, all-day last.
    public var upcoming: [CalendarEvent]
    public var week: [WeekDay]

    public init(now: Date, events: [CalendarEvent], calendar: Calendar = .current, locale: Locale = Locale(identifier: "en_US")) {
        var cal = calendar
        cal.locale = locale
        let df = DateFormatter()
        df.locale = locale; df.timeZone = cal.timeZone
        df.dateFormat = "EEE"; weekdayShort = df.string(from: now).uppercased()
        df.dateFormat = "EEEE"; weekdayLong = df.string(from: now)
        df.dateFormat = "MMMM"; monthName = df.string(from: now)
        dayNumber = cal.component(.day, from: now)

        let endOfDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        upcoming = events
            .filter { $0.end > now && $0.start < endOfDay }
            .sorted { a, b in
                if a.isAllDay != b.isAllDay { return !a.isAllDay }
                return a.start < b.start
            }

        let weekday = cal.component(.weekday, from: now) // 1 = Sunday
        let initials = ["S", "M", "T", "W", "T", "F", "S"]
        week = (1...7).map { wd in
            let date = cal.date(byAdding: .day, value: wd - weekday, to: now) ?? now
            return WeekDay(initial: initials[wd - 1], dayNumber: cal.component(.day, from: date), isToday: wd == weekday)
        }
    }

    public var nextEvent: CalendarEvent? { upcoming.first }

    /// "Now", "in 15 min", "in 1 hr", "2:00 PM", "All day".
    public static func relativeText(for event: CalendarEvent, now: Date, locale: Locale = Locale(identifier: "en_US"), timeZone: TimeZone = .current) -> String {
        if event.isAllDay { return "All day" }
        if event.start <= now && event.end > now { return "Now" }
        let minutes = Int((event.start.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 0 { return "Now" }
        if minutes < 60 { return "in \(minutes) min" }
        if minutes < 120 && minutes % 60 == 0 { return "in 1 hr" }
        return timeText(event.start, locale: locale, timeZone: timeZone)
    }

    public static func timeText(_ date: Date, locale: Locale = Locale(identifier: "en_US"), timeZone: TimeZone = .current) -> String {
        let df = DateFormatter()
        df.locale = locale; df.timeZone = timeZone
        df.dateFormat = "h:mm a"
        return df.string(from: date)
    }
}
