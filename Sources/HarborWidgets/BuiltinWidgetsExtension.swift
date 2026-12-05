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
    /// One weather model per city/unit, shared by the widgets that ask the same.
    private var weatherModels: [WeatherQuery: WeatherModel] = [:]
    private var calendarModel: CalendarModel?
    /// The shared (extension-wide) focus timer, and timers of widgets with their own lengths.
    private var focusModel: FocusTimerModel?
    private var instanceFocusModels: [UUID: FocusTimerModel] = [:]
    /// The shared pet, and pets of widgets with their own name.
    private var petModel: PetModel?
    private var instancePetModels: [UUID: PetModel] = [:]
    private var lastAppliedSettings: [String: JSONValue]?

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
        nowPlayingModel?.stop(); statsModel?.stop(); weatherModels.values.forEach { $0.stop() }
        calendarModel?.stop(); focusModel?.stop(); petModel?.stop()
        instanceFocusModels.values.forEach { $0.stop() }; instancePetModels.values.forEach { $0.stop() }
        nowPlayingModel = nil; statsModel = nil; weatherModels = [:]
        calendarModel = nil; focusModel = nil; petModel = nil
        instanceFocusModels = [:]; instancePetModels = [:]
        lastAppliedSettings = nil
        context = nil
    }

    /// Extension-wide settings changed: the shared timer and pet follow them, and
    /// widgets are rebuilt so each instance re-resolves its own settings (a widget
    /// without a city override moves to the new extension-wide city's model).
    private func applySettings(_ settings: [String: JSONValue]) {
        guard let context else { return }
        let wide = extensionWide
        focusModel?.updateConfiguration(wide.focusConfiguration)
        petModel?.setName(wide.petName)
        defer { lastAppliedSettings = settings }
        guard let previous = lastAppliedSettings, previous != settings else { return }
        context.reloadWidgets()
    }

    /// Manifest defaults overlaid with the user's extension-wide settings.
    static func extensionWideSettings(_ context: ExtensionContext) -> [String: JSONValue] {
        var values: [String: JSONValue] = [:]
        for field in context.manifest.settings { if let d = field.defaultValue { values[field.key] = d } }
        values.merge(context.settings) { _, user in user }
        return values
    }

    /// Settings with no instance overrides (the shared models use these).
    private var extensionWide: BuiltinWidgetSettings {
        guard let context else { return BuiltinWidgetSettings() }
        return BuiltinWidgetSettings(extensionWide: Self.extensionWideSettings(context))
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

    private func weather(_ query: WeatherQuery) -> WeatherModel {
        if let m = weatherModels[query] { return m }
        // Drop models no widget shows any more (e.g. a city that was changed).
        for (q, m) in weatherModels where m.isIdle { m.stop(); weatherModels[q] = nil }
        let m = WeatherModel(service: context?.services.weather)
        m.unit = query.unit
        m.city = query.city
        weatherModels[query] = m
        return m
    }

    private func calendar() -> CalendarModel {
        if let m = calendarModel { return m }
        let m = CalendarModel(service: context?.services.calendar)
        calendarModel = m
        return m
    }

    /// The shared timer, or the instance's own when it overrides any focus length.
    private func focus(_ settings: BuiltinWidgetSettings, instanceID: UUID) -> FocusTimerModel {
        let configuration = settings.focusConfiguration
        let owner = settings.focusTimerOwner(instanceID: instanceID)
        let existing: FocusTimerModel?
        if let owner { existing = instanceFocusModels[owner] } else { existing = focusModel }
        if let existing {
            // Not while SwiftUI is building views: publishing then is undefined.
            if existing.timer.configuration != configuration {
                Task { @MainActor in existing.updateConfiguration(configuration) }
            }
            return existing
        }
        let ctx = context
        let m = FocusTimerModel(configuration: configuration, storage: ctx?.storage,
                                storageKey: FocusTimerModel.storageKey(owner: owner)) { [weak ctx] title, body in
            ctx?.notify(title: title, body: body)
        }
        if let owner { instanceFocusModels[owner] = m } else { focusModel = m }
        return m
    }

    /// The shared pet, or the instance's own when it has its own name.
    private func pet(_ settings: BuiltinWidgetSettings, instanceID: UUID) -> PetModel {
        let name = settings.petName
        let owner = settings.petOwner(instanceID: instanceID)
        let existing: PetModel?
        if let owner { existing = instancePetModels[owner] } else { existing = petModel }
        if let existing {
            if existing.brain.state.name != name { Task { @MainActor in existing.setName(name) } }
            return existing
        }
        let m = PetModel(name: name, storage: context?.storage, storageKey: PetModel.storageKey(owner: owner),
                         stats: context?.services.systemStats != nil ? stats() : nil,
                         music: context?.services.nowPlaying != nil ? nowPlaying() : nil)
        if let owner { instancePetModels[owner] = m } else { petModel = m }
        return m
    }

    // MARK: - Views

    public func makeWidgetView(kind: String, context widget: WidgetContext) -> AnyView? {
        guard let w = BuiltinWidget(rawValue: kind) else { return nil }
        // Each instance's own settings win over the extension-wide ones.
        let settings = widget.builtinSettings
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
            return AnyView(CalendarWidget(model: calendar(), use24Hour: settings.use24HourClock))
        case .weather:
            return AnyView(WeatherWidget(model: weather(settings.weatherQuery)))
        case .systemStats:
            return AnyView(SystemStatsWidget(context: widget, model: stats()))
        case .focusTimer:
            return AnyView(FocusTimerWidget(model: focus(settings, instanceID: widget.instanceID)))
        case .pixelPet:
            return AnyView(PixelPetWidget(model: pet(settings, instanceID: widget.instanceID)))
        case .gif:
            return AnyView(GIFWidget(context: widget))
        case .timeWeather:
            return AnyView(TimeWeatherWidget(context: widget, model: weather(settings.weatherQuery)))
        }
    }

    // MARK: - Taps

    /// Now Playing: a click (anywhere but its buttons) opens where the music plays.
    public func handleTap(kind: String, context: InteractionContext) {
        guard kind == BuiltinWidget.nowPlaying.kind, let info = nowPlayingModel?.info else { return }
        NowPlayingSource.open(info)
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
            summary: "Clock, music, calendar, weather, time & weather, system stats, focus timer, pixel pet and GIF widgets.",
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
