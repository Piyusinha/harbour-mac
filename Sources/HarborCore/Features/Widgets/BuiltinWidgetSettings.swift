import Foundation

/// Setting keys of the built-in widgets (`harbor.builtin` manifest settings). Each
/// key can be set extension-wide (Settings → Extensions) and overridden per widget
/// instance (`WidgetInstance.configuration`, edited in the widget style pop-over).
public enum BuiltinWidgetSettingKey {
    public static let use24HourClock = "use24HourClock"
    public static let worldClocks = "worldClocks"
    public static let temperatureUnit = "temperatureUnit"
    public static let weatherCity = "weatherCity"
    public static let focusMinutes = "focusMinutes"
    public static let shortBreakMinutes = "shortBreakMinutes"
    public static let longBreakMinutes = "longBreakMinutes"
    public static let sessionsPerCycle = "sessionsPerCycle"
    public static let autoStartBreaks = "autoStartBreaks"
    public static let petName = "petName"
    public static let gifPath = "gifPath"

    /// Keys that shape the focus timer (a change starts a separate timer).
    public static let focusKeys = [focusMinutes, shortBreakMinutes, longBreakMinutes, sessionsPerCycle, autoStartBreaks]
}

public extension BuiltinWidget {
    /// The manifest settings this widget reads, in manifest order. The style
    /// pop-over shows only these, so a clock doesn't offer a pet name.
    var settingKeys: [String] {
        typealias K = BuiltinWidgetSettingKey
        switch self {
        case .analogClock, .digitalClock: return [K.use24HourClock, K.worldClocks]
        case .nowPlaying: return []
        case .calendarDate: return [K.use24HourClock]
        case .weather: return [K.temperatureUnit, K.weatherCity]
        case .systemStats: return [K.temperatureUnit]
        case .focusTimer: return K.focusKeys
        case .pixelPet: return [K.petName]
        case .gif: return [K.gifPath]
        case .timeWeather: return [K.use24HourClock, K.temperatureUnit, K.weatherCity]
        }
    }
}

/// Which manifest settings the widget style pop-over offers for one instance.
public enum WidgetConfigFields {
    /// Built-in widgets: only the fields the widget reads. Other extensions: every
    /// manifest setting (the SDK has no per-widget field list; `configuration(_:)`
    /// falls back to the extension-wide value for any key).
    public static func fields(_ settings: [ConfigField], extensionID: String, kind: String) -> [ConfigField] {
        guard extensionID == BuiltinWidget.extensionID, let w = BuiltinWidget(rawValue: kind) else { return settings }
        let keys = Set(w.settingKeys)
        return settings.filter { keys.contains($0.key) }
    }

    /// The value a field shows: the instance override, else the extension-wide
    /// setting, else the manifest default.
    public static func effectiveValue(_ field: ConfigField, instance: [String: JSONValue], extensionWide: [String: JSONValue]) -> JSONValue? {
        instance[field.key] ?? extensionWide[field.key] ?? field.defaultValue
    }

    /// Writes an override into `configuration`; nil (or `.null`) removes it so the
    /// widget follows the extension-wide setting again.
    public static func setOverride(_ value: JSONValue?, forKey key: String, in configuration: inout [String: JSONValue]) {
        if let value, !value.isNull { configuration[key] = value } else { configuration.removeValue(forKey: key) }
    }
}

/// Resolves built-in widget settings for one instance: the instance's own
/// configuration first, then the extension-wide settings, then the manifest
/// default. Pure; the widgets build it from `WidgetContext`.
public struct BuiltinWidgetSettings: Hashable, Sendable {
    public var instance: [String: JSONValue]
    public var extensionWide: [String: JSONValue]

    public init(instance: [String: JSONValue] = [:], extensionWide: [String: JSONValue] = [:]) {
        self.instance = instance; self.extensionWide = extensionWide
    }

    public func value(_ key: String) -> JSONValue? {
        if let v = instance[key], !v.isNull { return v }
        if let v = extensionWide[key], !v.isNull { return v }
        return nil
    }

    /// True when the instance overrides any of `keys`.
    public func overrides(anyOf keys: [String]) -> Bool {
        keys.contains { k in instance[k].map { !$0.isNull } ?? false }
    }

    private func string(_ key: String) -> String? { value(key)?.stringValue }
    /// Numbers may arrive as strings from text fields or hand-edited JSON.
    private func number(_ key: String) -> Double? {
        switch value(key) {
        case .number(let n)?: return n
        case .string(let s)?: return Double(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    public var use24HourClock: Bool { value(BuiltinWidgetSettingKey.use24HourClock)?.boolValue ?? false }

    public var worldClocks: [WorldClockCity] {
        guard let s = string(BuiltinWidgetSettingKey.worldClocks) else { return WorldClockCity.defaults }
        return WorldClockCity.parseList(s)
    }

    public var temperatureUnit: TemperatureUnit {
        string(BuiltinWidgetSettingKey.temperatureUnit)?.lowercased() == "fahrenheit" ? .fahrenheit : .celsius
    }

    /// nil (blank) means the Mac's location.
    public var weatherCity: String? { WeatherQuery.normalizedCity(string(BuiltinWidgetSettingKey.weatherCity)) }

    public var weatherQuery: WeatherQuery { WeatherQuery(city: weatherCity, unit: temperatureUnit) }

    public var focusConfiguration: FocusTimerConfiguration {
        func minutes(_ key: String, _ fallback: Double) -> Double {
            guard let v = number(key), v > 0, v.isFinite else { return fallback }
            return v
        }
        typealias K = BuiltinWidgetSettingKey
        return FocusTimerConfiguration(focusDuration: minutes(K.focusMinutes, 25) * 60,
                                       shortBreakDuration: minutes(K.shortBreakMinutes, 5) * 60,
                                       longBreakDuration: minutes(K.longBreakMinutes, 15) * 60,
                                       sessionsBeforeLongBreak: Int(min(minutes(K.sessionsPerCycle, 4), 100)),
                                       autoStartBreaks: value(K.autoStartBreaks)?.boolValue ?? true,
                                       autoStartFocus: false)
    }

    /// The focus timer an instance uses: nil = the shared, extension-wide timer;
    /// otherwise the instance has its own lengths and its own timer.
    public func focusTimerOwner(instanceID: UUID) -> UUID? {
        overrides(anyOf: BuiltinWidgetSettingKey.focusKeys) ? instanceID : nil
    }

    public var petName: String {
        let name = string(BuiltinWidgetSettingKey.petName)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? "Pinch" : name
    }

    /// The pet an instance shows: nil = the shared pet; an instance with its own
    /// name gets its own pet.
    public func petOwner(instanceID: UUID) -> UUID? {
        overrides(anyOf: [BuiltinWidgetSettingKey.petName]) ? instanceID : nil
    }

    /// The configured GIF path (instance, else extension default); nil when blank.
    public var gifPath: String? {
        guard let p = string(BuiltinWidgetSettingKey.gifPath)?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty else { return nil }
        return p
    }
}

/// What a weather widget asks for. Weather models are keyed by it, so two widgets
/// with different cities or units each get their own forecast, and widgets with
/// the same query share one model (and one refresh loop).
public struct WeatherQuery: Hashable, Sendable {
    /// nil = the Mac's location.
    public var city: String?
    public var unit: TemperatureUnit

    public init(city: String?, unit: TemperatureUnit) {
        self.city = Self.normalizedCity(city); self.unit = unit
    }

    /// Trims whitespace and collapses inner runs of spaces; blank becomes nil.
    public static func normalizedCity(_ city: String?) -> String? {
        guard let city else { return nil }
        let words = city.split(whereSeparator: { $0.isWhitespace })
        return words.isEmpty ? nil : words.joined(separator: " ")
    }

    /// Case-insensitive identity: "london" and "London " share a model.
    public var cacheKey: String { "\(unit.rawValue)|\(city?.lowercased() ?? "")" }

    public static func == (a: WeatherQuery, b: WeatherQuery) -> Bool { a.cacheKey == b.cacheKey }
    public func hash(into h: inout Hasher) { h.combine(cacheKey) }
}
