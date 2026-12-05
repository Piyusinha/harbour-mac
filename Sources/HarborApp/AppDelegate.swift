import AppKit
import ClaudeStatusPlugin
import HarborCore
import HarborPlatform
import HarborExtensionHost

/// App lifecycle: builds the container, hides/restores the system Dock,
/// creates dock windows and the menu bar item, and shows onboarding once.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var container: AppContainer?
    private var windows: DockWindowManager?
    private var auxiliary: AuxiliaryWindows?
    private var statusMenu: StatusMenuController?
    private var watchdog: CrashWatchdog?
    private var toasts: ExtensionToastController?
    private var systemAppearance: SystemAppearanceObserver?
    private var wallpaperTint: WallpaperTintObserver?
    private var hotKeys: GlobalHotKeyController?
    private var signalSources: [DispatchSourceSignal] = []
    private var didRestoreDock = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Design review: render the Agents panel with sample data and quit.
        if let folder = ProcessInfo.processInfo.environment["HARBOR_SNAPSHOT_AGENTS"], !folder.isEmpty {
            AgentsPanelSnapshot.render(into: URL(fileURLWithPath: folder))
            return
        }
        let container = AppContainer()
        self.container = container
        let store = container.store

        // 1. Safety first: undo anything a crashed session left behind.
        let watchdog = CrashWatchdog(directory: AppInfo.supportDirectory, logger: container.logger)
        if watchdog.previousSessionCrashed {
            container.logger.warning("Previous session did not exit cleanly; restoring the system Dock", category: "app")
        }
        (container.services.systemDock as? SystemDockController)?.restoreIfNeededAfterCrash()
        // Safe Mode: ⇧ held at launch, or a crash loop. Pauses folder extensions for this session.
        let crashes = watchdog.recordLaunch()
        if let reason = SafeModePolicy.reason(shiftHeld: NSEvent.modifierFlags.contains(.shift), consecutiveCrashes: crashes) {
            container.registry.enterSafeMode(reason)
        }
        container.registry.safeModeEnded = { [weak watchdog] in watchdog?.resetCrashCount() }
        watchdog.markRunning()
        self.watchdog = watchdog
        installSignalHandlers()

        // 2. Hide the system Dock if the user wants Harbor to replace it.
        if store.behaviour.hideSystemDock && store.settings.hasCompletedOnboarding {
            do {
                try container.services.systemDock.setSystemDockHidden(true)
                try container.services.systemDock.alignHiddenDock(to: store.behaviour.position)
            }
            catch { store.reportError("Couldn't hide the system Dock: \(error.localizedDescription)") }
        }

        // 3. Follow the system's Light/Dark appearance (DockAppearance.followSystemAppearance).
        systemAppearance = SystemAppearanceObserver { [weak store] dark in store?.setSystemIsDark(dark) }
        // Tinted glass follows each display's wallpaper when "Match wallpaper" is on.
        wallpaperTint = WallpaperTintObserver(store: store)

        // 4. Windows.
        let auxiliary = AuxiliaryWindows(store: store, registry: container.registry)
        self.auxiliary = auxiliary
        let windows = DockWindowManager(store: store, registry: container.registry)
        windows.onOpenSettings = { [weak auxiliary] in auxiliary?.showSettings() }
        windows.onPresentGallery = { [weak auxiliary] in auxiliary?.showGallery() }
        windows.start()
        self.windows = windows
        statusMenu = StatusMenuController(store: store, windows: windows, auxiliary: auxiliary)
        statusMenu?.registry = container.registry
        toasts = ExtensionToastController(store: store, registry: container.registry)

        // 5. Global shortcuts (⌥⌘D, ⌥⇧⌘D), while enabled in Settings → Behaviour.
        let hotKeys = GlobalHotKeyController(service: container.hotKeys, store: store, windows: windows)
        hotKeys.start()
        self.hotKeys = hotKeys

        if !store.settings.hasCompletedOnboarding { auxiliary.showOnboarding() }

        // "Open Harbor at login" is stored in settings; macOS keeps the login item. Keep
        // them in step (e.g. after Harbor moved to /Applications, or a settings import).
        let login = container.services.launchAtLogin
        if store.behaviour.launchAtLogin != login.isEnabled {
            do { try login.setEnabled(store.behaviour.launchAtLogin) }
            catch { container.logger.warning("Couldn't update the login item: \(error)", category: "app") }
        }

        Task { await container.start() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        auxiliary?.showSettings()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        shutdown()
    }

    /// Saves state, restores the system Dock and clears the crash marker. Idempotent.
    private func shutdown() {
        guard !didRestoreDock else { return }
        didRestoreDock = true
        container?.store.saveNow()
        container?.registry.deactivateAll()
        hotKeys?.stop()
        windows?.stop()
        systemAppearance?.stop()
        wallpaperTint?.stop()
        do { try container?.services.systemDock.restoreOriginalState() }
        catch { container?.logger.error("Restoring the system Dock failed: \(error)", category: "app") }
        watchdog?.markCleanExit()
    }

    /// SIGTERM/SIGINT (logout, `kill`, Xcode stop) also restore the Dock.
    private func installSignalHandlers() {
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    self?.shutdown()
                    exit(0)
                }
            }
            source.resume()
            signalSources.append(source)
        }
    }
}
