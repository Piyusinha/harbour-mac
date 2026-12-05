import Foundation
import HarborCore

/// Every system service the UI needs, injected by the composition root
/// (`HarborApp/AppContainer.swift`). Tests/previews pass fakes.
public struct DockServices {
    public var runningApps: RunningAppsProviding
    public var appControl: AppControlling
    public var badges: BadgeProviding
    public var trash: TrashProviding
    public var fileStacks: FileStackProviding
    public var windows: WindowProviding
    public var displays: DisplayProviding
    public var systemDock: SystemDockControlling
    public var permissions: PermissionsProviding
    public var launchAtLogin: LaunchAtLoginControlling
    public var nowPlaying: NowPlayingProviding
    public var systemStats: SystemStatsProviding
    public var weather: WeatherProviding
    public var calendar: CalendarProviding
    public var logger: HarborLogger
    /// Installed apps' use history, for the smart dock's suggestions (nil: Harbor's own counts only).
    public var appHistory: AppHistoryProviding?

    public init(runningApps: RunningAppsProviding, appControl: AppControlling, badges: BadgeProviding, trash: TrashProviding,
                fileStacks: FileStackProviding, windows: WindowProviding, displays: DisplayProviding, systemDock: SystemDockControlling,
                permissions: PermissionsProviding, launchAtLogin: LaunchAtLoginControlling, nowPlaying: NowPlayingProviding,
                systemStats: SystemStatsProviding, weather: WeatherProviding, calendar: CalendarProviding, logger: HarborLogger,
                appHistory: AppHistoryProviding? = nil) {
        self.runningApps = runningApps; self.appControl = appControl; self.badges = badges; self.trash = trash
        self.fileStacks = fileStacks; self.windows = windows; self.displays = displays; self.systemDock = systemDock
        self.permissions = permissions; self.launchAtLogin = launchAtLogin; self.nowPlaying = nowPlaying
        self.systemStats = systemStats; self.weather = weather; self.calendar = calendar; self.logger = logger
        self.appHistory = appHistory
    }
}
