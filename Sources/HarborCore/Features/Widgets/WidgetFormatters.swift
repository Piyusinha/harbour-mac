import Foundation

/// Compact, widget-friendly formatting (deterministic; no locale-dependent
/// separators so tests are stable).
public enum WidgetFormat {
    /// "212 GB", "11.4 GB", "980 MB", "12 KB". Decimal (1000-based) like Finder.
    public static func bytes(_ value: UInt64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var v = Double(value)
        var i = 0
        while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
        if i == 0 { return "\(value) B" }
        return (v < 10 ? String(format: "%.1f", v) : String(format: "%.0f", v)) + " " + units[i]
    }

    /// "1.2 MB/s", "220 KB/s", "0 KB/s".
    public static func rate(_ bytesPerSecond: Double) -> String {
        let b = max(0, bytesPerSecond)
        if b < 1000 { return String(format: "%.0f KB/s", b / 1000) }
        return bytes(UInt64(b)) + "/s"
    }

    /// "47°" or "47°C". Converts from Celsius when `unit` is Fahrenheit.
    public static func temperature(_ celsius: Double, unit: TemperatureUnit = .celsius, showUnit: Bool = false) -> String {
        let v = unit == .celsius ? celsius : celsius * 9 / 5 + 32
        return String(format: "%.0f", v.rounded()) + (showUnit ? unit.symbol : "°")
    }

    /// Temperature already expressed in `unit` (e.g. a WeatherReport value).
    public static func degrees(_ value: Double) -> String {
        let r = value.rounded()
        return String(format: "%.0f°", r == 0 ? 0 : r) // avoid "-0°"
    }

    /// "16%".
    public static func percent(_ fraction: Double) -> String {
        String(format: "%.0f%%", (fraction.clamped(to: 0...1) * 100).rounded())
    }

    /// "3:58", "1:02:05", "0:00". Negative or non-finite → "0:00".
    public static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0:00" }
        let s = Int(seconds.rounded(.down))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
