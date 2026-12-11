import Foundation

// Contracts between the domain/UI layers and the platform layer.
// Implementations live in HarborPlatform (macOS); tests and previews use the
// in-memory fakes in HarborCore/Services/Fakes.swift.
//
// Observation uses `subscribe(_:) -> HarborSubscription` (see Broadcaster) so the
// contracts stay Foundation-only. Handlers may be called on any thread; UI
// adapters hop to the main actor.

/// The regular (Dock-visible) running apps. macOS: `WorkspaceRunningAppsService` (NSWorkspace).
public protocol RunningAppsProviding: AnyObject {
    var runningApps: [RunningAppInfo] { get }
    func subscribe(_ handler: @escaping ([RunningAppInfo]) -> Void) -> HarborSubscription
}

/// Launching, activating, hiding, quitting apps and opening files. macOS: `WorkspaceAppController`.
public protocol AppControlling: AnyObject {
    /// Launches or activates the app.
    func open(_ app: AppReference) async throws
    func activate(processID: Int32)
    func hide(processID: Int32)
    func unhide(processID: Int32)
    func quit(processID: Int32, force: Bool)
    func open(files: [String], with app: AppReference) async throws
    func openFile(_ path: String)
    func revealInFinder(_ path: String)
    /// Resolves an app's on-disk path (for icons), or nil when not installed.
    func path(for app: AppReference) -> String?
    /// Opens a new window of the app (dock menu "New Window"); `processID` is
    /// the running instance, nil when not running. Has a default (below).
    func openNewWindow(_ app: AppReference, processID: Int32?) async throws
}

extension AppControlling {
    /// Opens a new window of the app (dock menu "New Window"). Default: open
    /// (launch, or reopen a running app). `WorkspaceAppController` presses the
    /// app's own "New Window" menu item when Accessibility is granted.
    public func openNewWindow(_ app: AppReference, processID: Int32?) async throws { try await open(app) }
}

/// Badges and attention requests of other apps. macOS: `DockBadgeService` (AX on the hidden system Dock).
public protocol BadgeProviding: AnyObject {
    /// Badge text keyed by bundle identifier.
    var badges: [String: String] { get }
    /// Bundle identifiers whose dock tile is requesting attention (bouncing).
    var attention: Set<String> { get }
    func subscribe(_ handler: @escaping ([String: String], Set<String>) -> Void) -> HarborSubscription
}

/// The current media session and transport controls. macOS: `NowPlayingService`.
public protocol NowPlayingProviding: AnyObject {
    var nowPlaying: NowPlayingInfo? { get }
    func subscribe(_ handler: @escaping (NowPlayingInfo?) -> Void) -> HarborSubscription
    func send(_ command: MediaCommand)
    func seek(to seconds: TimeInterval)
}

/// CPU, memory, disk, network, temperature and battery samples. macOS: `SystemStatsService`.
public protocol SystemStatsProviding: AnyObject {
    var latest: SystemSnapshot? { get }
    /// Starts sampling while at least one subscriber exists.
    func subscribe(interval: TimeInterval, _ handler: @escaping (SystemSnapshot) -> Void) -> HarborSubscription
}

/// Current conditions for the user's location or a chosen city. macOS: `WeatherService` (Open-Meteo).
public protocol WeatherProviding: AnyObject {
    /// Current conditions for `city` (geocoded), or for the Mac's location when `city` is nil.
    /// The city is a per-call argument, not shared state, so one extension's choice never
    /// changes what another extension (or a built-in widget) sees.
    func currentWeather(unit: TemperatureUnit, city: String?) async throws -> WeatherReport
}

extension WeatherProviding {
    /// Current conditions for the Mac's location.
    public func currentWeather(unit: TemperatureUnit) async throws -> WeatherReport {
        try await currentWeather(unit: unit, city: nil)
    }
}

/// Calendar access and upcoming events. macOS: `EventKitCalendarService`.
public protocol CalendarProviding: AnyObject {
    var authorization: PermissionState { get }
    func requestAccess() async -> Bool
    func events(from: Date, to: Date) async throws -> [CalendarEvent]
    func subscribeToChanges(_ handler: @escaping () -> Void) -> HarborSubscription
}

/// Folder contents for dock stacks, with change notifications. macOS: `FileStackService`.
public protocol FileStackProviding: AnyObject {
    func contents(of stack: FileStack) throws -> [FileEntry]
    func subscribe(to stack: FileStack, _ handler: @escaping ([FileEntry]) -> Void) -> HarborSubscription
}

/// Trash state and actions. macOS: `TrashService`.
public protocol TrashProviding: AnyObject {
    var isFull: Bool { get }
    func subscribe(_ handler: @escaping (Bool) -> Void) -> HarborSubscription
    func moveToTrash(_ paths: [String]) throws
    func openTrash()
    func emptyTrash() async throws
}

/// Windows of a running app, their actions and thumbnails. macOS: `WindowService` (AX + ScreenCaptureKit).
public protocol WindowProviding: AnyObject {
    func windows(forProcessID pid: Int32) -> [WindowInfo]
    func focus(_ window: WindowInfo)
    func minimize(_ window: WindowInfo)
    func close(_ window: WindowInfo)
    /// PNG data of the window, scaled to fit `maxSize`. Nil while captures are off.
    func thumbnail(for window: WindowInfo, maxSize: CGSize) async -> Data?
    /// Whether window images may be captured at all (Settings › Behaviour ›
    /// "Capture window images"). Off stops background snapshots and thumbnails.
    var capturesWindowImages: Bool { get set }
}

/// Connected displays. macOS: `ScreenDisplayService`.
public protocol DisplayProviding: AnyObject {
    var displays: [DisplayInfo] { get }
    func subscribe(_ handler: @escaping ([DisplayInfo]) -> Void) -> HarborSubscription
}

/// Hides and restores the macOS Dock. macOS: `SystemDockController`.
public protocol SystemDockControlling: AnyObject {
    var isSystemDockHidden: Bool { get }
    /// Hides (or restores) the system Dock using `defaults` + `killall Dock`.
    func setSystemDockHidden(_ hidden: Bool) throws
    /// Restores whatever the user had before Harbor touched the Dock.
    func restoreOriginalState() throws
    /// While hidden: moves the system Dock to Harbor's edge so macOS's window
    /// animations go to and from Harbor (restored with everything else).
    func alignHiddenDock(to position: DockPosition) throws
}

public extension SystemDockControlling {
    func alignHiddenDock(to position: DockPosition) throws {}
}

/// State and requests for the system permissions Harbor uses. macOS: `PermissionsService`.
public protocol PermissionsProviding: AnyObject {
    func state(of permission: SystemPermission) -> PermissionState
    func request(_ permission: SystemPermission) async -> PermissionState
    func openSystemSettings(for permission: SystemPermission)
}

/// Harbor's own login item. macOS: `LaunchAtLoginService` (SMAppService).
public protocol LaunchAtLoginControlling: AnyObject {
    var isEnabled: Bool { get }
    func setEnabled(_ enabled: Bool) throws
}

/// System-wide keyboard shortcuts (Carbon `RegisterEventHotKey` on macOS).
public protocol GlobalHotKeyRegistering: AnyObject {
    /// Registers `combo`; `handler` runs on the main thread when it is pressed.
    /// Cancel the subscription to unregister. Throws `HotKeyError`.
    func register(_ combo: HotKeyCombo, handler: @escaping () -> Void) throws -> HarborSubscription
}

/// Simple per-extension key-value storage. Implementations: `FileKeyValueStore` (one JSON
/// file per extension) and `InMemoryKeyValueStore` (tests).
public protocol KeyValueStoring: AnyObject {
    func value(forKey key: String) -> JSONValue?
    func set(_ value: JSONValue?, forKey key: String)
}
