import SwiftUI
import HarborCore
import HarborSDK

/// Harbor's built-in widgets, implemented as an ordinary extension so they go
/// through exactly the same SDK path (manifest, permissions, phases) as
/// third-party widgets.
@MainActor
public final class BuiltinWidgetsExtension: HarborExtension {
    public nonisolated static let extensionID = BuiltinWidget.extensionID

    public let manifest: ExtensionManifest = BuiltinWidgetsExtension.makeManifest()

    private var context: ExtensionContext?
    private var settingsSubscription: HarborCore.HarborSubscription?

    // Shared models, created lazily on first use.
    private var nowPlayingModel: NowPlayingModel?
    private var statsModel: SystemStatsModel?
    private var weatherModel: WeatherModel?
    private var calendarModel: CalendarModel?
    private var focusModel: FocusTimerModel?
    private var petModel: PetModel?

    public init() {}

    // MARK: - Lifecycle

    public func activate(context: ExtensionContext) async throws {
        self.context = context
        applySettings(context.settings)
        settingsSubscription = context.observeSettings { [weak self] settings in
            Task { @MainActor in self?.applySettings(settings) }
        }
    }

    public func deactivate() {
        settingsSubscription?.cancel(); settingsSubscription = nil
        nowPlayingModel?.stop(); statsModel?.stop(); weatherModel?.stop()
        calendarModel?.stop(); focusModel?.stop(); petModel?.stop()
        nowPlayingModel = nil; statsModel = nil; weatherModel = nil
        calendarModel = nil; focusModel = nil; petModel = nil
        context = nil
    }

    private func applySettings(_ settings: [String: JSONValue]) {
        guard let context else { return }
        weatherModel?.city = weatherCity
        weatherModel?.unit = temperatureUnit
        weatherModel?.refresh(force: true)
        focusModel?.updateConfiguration(focusConfiguration)
        if let name = context.setting("petName")?.stringValue { petModel?.setName(name) }
    }

    /// The extension-wide "City" setting; nil (empty) means the Mac's location.
    private var weatherCity: String? {
        guard let city = context?.setting("weatherCity")?.stringValue, !city.isEmpty else { return nil }
        return city
    }

    private var temperatureUnit: TemperatureUnit {
        context?.setting("temperatureUnit")?.stringValue == "fahrenheit" ? .fahrenheit : .celsius
    }

    private var focusConfiguration: FocusTimerConfiguration {
        func minutes(_ key: String, _ fallback: Double) -> Double {
            let v = context?.setting(key)?.doubleValue ?? fallback
            return v > 0 ? v : fallback
        }
        return FocusTimerConfiguration(focusDuration: minutes("focusMinutes", 25) * 60,
                                       shortBreakDuration: minutes("shortBreakMinutes", 5) * 60,
                                       longBreakDuration: minutes("longBreakMinutes", 15) * 60,
                                       sessionsBeforeLongBreak: Int(minutes("sessionsPerCycle", 4)),
                                       autoStartBreaks: context?.setting("autoStartBreaks")?.boolValue ?? true,
                                       autoStartFocus: false)
    }

    // MARK: - Shared models

    private func nowPlaying() -> NowPlayingModel {
        if let m = nowPlayingModel { return m }
        let m = NowPlayingModel(service: context?.services.nowPlaying)
        nowPlayingModel = m
        return m
    }

    private func stats() -> SystemStatsModel {
        if let m = statsModel { return m }
        let m = SystemStatsModel(service: context?.services.systemStats)
        statsModel = m
        return m
    }

    private func weather() -> WeatherModel {
        if let m = weatherModel { return m }
        let m = WeatherModel(service: context?.services.weather)
        m.unit = temperatureUnit
        m.city = weatherCity
        weatherModel = m
        return m
    }

    private func calendar() -> CalendarModel {
        if let m = calendarModel { return m }
        let m = CalendarModel(service: context?.services.calendar)
        calendarModel = m
        return m
    }

    private func focus() -> FocusTimerModel {
        if let m = focusModel { return m }
        let ctx = context
        let m = FocusTimerModel(configuration: focusConfiguration, storage: ctx?.storage) { [weak ctx] title, body in
            ctx?.notify(title: title, body: body)
        }
        focusModel = m
        return m
    }

    private func pet() -> PetModel {
        if let m = petModel { return m }
        let name = context?.setting("petName")?.stringValue ?? "Pinch"
        let m = PetModel(name: name.isEmpty ? "Pinch" : name, storage: context?.storage,
                         stats: context?.services.systemStats != nil ? stats() : nil,
                         music: context?.services.nowPlaying != nil ? nowPlaying() : nil)
        petModel = m
        return m
    }

    // MARK: - Views

    public func makeWidgetView(kind: String, context widget: WidgetContext) -> AnyView? {
        guard let w = BuiltinWidget(rawValue: kind) else { return nil }
        switch w {
        case .analogClock:
            if widget.variant == "digital" { return AnyView(DigitalClockWidget(context: widget)) }
            return AnyView(AnalogClockWidget(context: widget))
        case .digitalClock:
            if widget.variant == "analog" { return AnyView(AnalogClockWidget(context: widget)) }
            return AnyView(DigitalClockWidget(context: widget))
        case .nowPlaying:
            return AnyView(NowPlayingWidget(model: nowPlaying()))
        case .calendarDate:
            return AnyView(CalendarWidget(model: calendar()))
        case .weather:
            return AnyView(WeatherWidget(model: weather()))
        case .systemStats:
            return AnyView(SystemStatsWidget(context: widget, model: stats()))
        case .focusTimer:
            return AnyView(FocusTimerWidget(model: focus()))
        case .pixelPet:
            return AnyView(PixelPetWidget(model: pet()))
        case .gif:
            return AnyView(GIFWidget(context: widget))
        }
    }

    // MARK: - Manifest

    nonisolated static func makeManifest() -> ExtensionManifest {
        let widgets: [WidgetContribution] = BuiltinWidget.allCases.map { w in
            WidgetContribution(kind: w.kind, name: w.displayName, summary: w.summary, symbolName: w.symbolName,
                               sizes: w.supportedSizes, defaultSize: w.defaultSize, refreshInterval: nil, variants: variants(for: w))
        }
        return ExtensionManifest(
            id: extensionID,
            name: "Harbor Widgets",
            version: SemanticVersion(1, 0, 0),
            author: "Harbor",
            summary: "Clock, music, calendar, weather, system stats, focus timer, pixel pet and GIF widgets.",
            symbolName: "square.grid.2x2",
            runtime: .builtin,
            permissions: [
                .mediaControl, .systemStats, .calendar, .location, .notifications,
                .network(hosts: ["api.open-meteo.com", "geocoding-api.open-meteo.com"]),
                .automation(bundleID: "com.apple.Music"), .automation(bundleID: "com.spotify.client"),
            ],
            widgets: widgets,
            settings: [
                ConfigField(key: "use24HourClock", label: "24-hour clock", type: .toggle, defaultValue: false),
                ConfigField(key: "worldClocks", label: "World clocks", type: .text, defaultValue: "London=Europe/London, Tokyo=Asia/Tokyo",
                            help: "Comma-separated City=Time/Zone pairs shown on the large clock."),
                ConfigField(key: "temperatureUnit", label: "Temperature unit", type: .choice, defaultValue: "celsius", choices: ["celsius", "fahrenheit"]),
                ConfigField(key: "weatherCity", label: "Weather city", type: .text, defaultValue: "",
                            help: "Leave empty to use your Mac's location."),
                ConfigField(key: "focusMinutes", label: "Focus minutes", type: .number, defaultValue: 25),
                ConfigField(key: "shortBreakMinutes", label: "Short break minutes", type: .number, defaultValue: 5),
                ConfigField(key: "longBreakMinutes", label: "Long break minutes", type: .number, defaultValue: 15),
                ConfigField(key: "sessionsPerCycle", label: "Sessions before a long break", type: .number, defaultValue: 4),
                ConfigField(key: "autoStartBreaks", label: "Start breaks automatically", type: .toggle, defaultValue: true),
                ConfigField(key: "petName", label: "Pet name", type: .text, defaultValue: "Pinch"),
                ConfigField(key: "gifPath", label: "Default GIF", type: .path, defaultValue: "",
                            help: "Each GIF widget can also pick its own image."),
            ])
    }

    nonisolated private static func variants(for w: BuiltinWidget) -> [String]? {
        switch w {
        case .analogClock, .digitalClock: return ["analog", "digital"]
        case .systemStats: return StatsMetric.allCases.map(\.rawValue)
        default: return nil
        }
    }
}
