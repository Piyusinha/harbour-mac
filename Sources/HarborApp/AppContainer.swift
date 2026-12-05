import Foundation
import HarborCore
import HarborSDK
import HarborPlatform
import HarborExtensionHost
import HarborWidgets
import ClaudeStatusPlugin
// Not in the stub type-check (scripts/stub-typecheck.sh has no AVFoundation/Speech stand-ins).
#if canImport(HarborDictationPlugin)
import HarborDictationPlugin
#endif
import HarborUI

/// Composition root: builds every service once and wires the object graph.
/// Nothing else in the app constructs platform services, so tests and previews
/// can assemble the same graph from fakes.
@MainActor
final class AppContainer {
    let logger: HarborLogger
    let services: DockServices
    let store: DockStore
    let registry: ExtensionRegistry
    /// Global shortcuts (Carbon hot keys).
    let hotKeys: GlobalHotKeyRegistering = CarbonHotKeyService()
    private let hostAdapter: StoreExtensionHostAdapter

    init() {
        let logger = OSLogLogger()
        self.logger = logger
        let supportDirectory = AppInfo.supportDirectory
        try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)

        let services = DockServices(
            runningApps: WorkspaceRunningAppsService(),
            appControl: WorkspaceAppController(),
            badges: DockBadgeService(),
            trash: TrashService(),
            fileStacks: FileStackService(),
            windows: WindowService(),
            displays: ScreenDisplayService(),
            systemDock: SystemDockController(logger: logger),
            permissions: PermissionsService(),
            launchAtLogin: LaunchAtLoginService(),
            nowPlaying: NowPlayingService(logger: logger),
            systemStats: SystemStatsService(),
            weather: WeatherService(),
            calendar: EventKitCalendarService(),
            logger: logger,
            appHistory: SpotlightAppHistoryService())
        self.services = services

        let settingsStore = JSONFileSettingsStore(fileURL: supportDirectory.appendingPathComponent("settings.json"), logger: logger)
        let store = DockStore(store: settingsStore, services: services)
        self.store = store

        let extensionServices = ExtensionServices(
            nowPlaying: services.nowPlaying, systemStats: services.systemStats, weather: services.weather,
            calendar: services.calendar, runningApps: services.runningApps, appControl: services.appControl)
        let registry = ExtensionRegistry(
            services: extensionServices, logger: logger, supportDirectory: supportDirectory, hostVersion: AppInfo.version,
            stateProvider: { id in store.extensionState(id) },
            stateWriter: { id, state in store.setExtensionState(id, state) })
        self.registry = registry

        registry.register(builtin: BuiltinWidgetsExtension())
        // Opt-in: offered in Settings › Extensions › Discover until the user adds them.
        registry.register(builtin: ClaudeStatusExtension(), enabledByDefault: false)
        #if canImport(HarborDictationPlugin)
        registry.register(builtin: DictationExtension(), enabledByDefault: false)
        #endif

        hostAdapter = StoreExtensionHostAdapter(store: store)
        registry.hostDelegate = hostAdapter
        registry.developerMode = store.settings.developerMode
        registry.developerModeChanged = { [weak store] on in store?.setDeveloperMode(on) }
        if let examples = Bundle.main.resourceURL?.appendingPathComponent("Examples", isDirectory: true),
           FileManager.default.fileExists(atPath: examples.path) {
            registry.examplesDirectory = examples
        }
    }

    /// Async start-up work (extension discovery and activation).
    func start() async {
        await registry.discover()
    }
}

/// Forwards badges, progress and status pills published by extensions into the dock store.
@MainActor
final class StoreExtensionHostAdapter: ExtensionHostDelegate {
    private weak var store: DockStore?
    init(store: DockStore) { self.store = store }

    func extensionSetBadge(_ badge: String?, bundleID: String) { store?.setExtensionBadge(badge, forAppBundleID: bundleID) }
    func extensionSetProgress(_ progress: Double?, bundleID: String) { store?.setProgress(progress, forAppBundleID: bundleID) }
    func extensionSetStatus(_ status: AppStatus?, bundleID: String) { store?.setStatus(status, forAppBundleID: bundleID) }
    func extensionSetTransientWidget(_ item: DockItem?, extensionID: String) { store?.setTransientWidget(item, extensionID: extensionID) }
}
