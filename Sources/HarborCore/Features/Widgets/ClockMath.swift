import Foundation

/// Analog clock geometry. Angles are degrees clockwise from 12 o'clock.
public struct ClockHands: Equatable, Sendable {
    public var hour: Double
    public var minute: Double
    public var second: Double

    public init(hour: Double, minute: Double, second: Double) {
        self.hour = hour; self.minute = minute; self.second = second
    }

    /// Hand angles for `date` in `timeZone`. Hour and minute hands move smoothly.
    public init(date: Date, calendar: Calendar = .current, timeZone: TimeZone = .current) {
        var cal = calendar
        cal.timeZone = timeZone
        let c = cal.dateComponents([.hour, .minute, .second, .nanosecond], from: date)
        let h = Double((c.hour ?? 0) % 12), m = Double(c.minute ?? 0)
        let s = Double(c.second ?? 0) + Double(c.nanosecond ?? 0) / 1e9
        self.init(hour: h * 30 + m * 0.5 + s / 120, minute: m * 6 + s * 0.1, second: s * 6)
    }
}

/// Digital clock text parts.
public struct DigitalTime: Equatable, Sendable {
    public var hours: String
    public var minutes: String
    public var seconds: String
    /// "AM"/"PM" or nil in 24-hour mode.
    public var period: String?

    public init(date: Date, use24Hour: Bool, calendar: Calendar = .current, timeZone: TimeZone = .current) {
        var cal = calendar
        cal.timeZone = timeZone
        let c = cal.dateComponents([.hour, .minute, .second], from: date)
        let h = c.hour ?? 0
        if use24Hour {
            hours = String(format: "%02d", h); period = nil
        } else {
            let h12 = h % 12 == 0 ? 12 : h % 12
            hours = String(h12); period = h < 12 ? "AM" : "PM"
        }
        minutes = String(format: "%02d", c.minute ?? 0)
        seconds = String(format: "%02d", c.second ?? 0)
    }

    public var hourMinute: String { "\(hours):\(minutes)" }
}

/// A city shown on the world-clock variant.
public struct WorldClockCity: Codable, Hashable, Sendable {
    public var name: String
    public var timeZoneIdentifier: String
    public init(name: String, timeZoneIdentifier: String) { self.name = name; self.timeZoneIdentifier = timeZoneIdentifier }
    public var timeZone: TimeZone? { TimeZone(identifier: timeZoneIdentifier) }

    public static let defaults = [WorldClockCity(name: "London", timeZoneIdentifier: "Europe/London"),
                                  WorldClockCity(name: "Tokyo", timeZoneIdentifier: "Asia/Tokyo")]

    /// Parses "London=Europe/London, Tokyo=Asia/Tokyo"; invalid zones are dropped.
    public static func parseList(_ s: String) -> [WorldClockCity] {
        s.split(separator: ",").compactMap { part in
            let kv = part.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard kv.count == 2, TimeZone(identifier: kv[1]) != nil, !kv[0].isEmpty else { return nil }
            return WorldClockCity(name: kv[0], timeZoneIdentifier: kv[1])
        }
    }
}
