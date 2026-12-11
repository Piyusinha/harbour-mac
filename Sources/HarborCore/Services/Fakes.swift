import Foundation

// In-memory implementations of every service contract. Used by unit tests,
// SwiftUI previews and as safe fallbacks when a real service can't start.
// They are deliberately simple: state is mutable from the outside and changes
// are broadcast synchronously to subscribers.

public final class FakeRunningAppsService: RunningAppsProviding {
    private let broadcaster: Broadcaster<[RunningAppInfo]>
    public var runningApps: [RunningAppInfo] { broadcaster.latest ?? [] }
    public init(_ apps: [RunningAppInfo] = []) { broadcaster = Broadcaster(initial: apps) }
    public func set(_ apps: [RunningAppInfo]) { broadcaster.publish(apps) }
    public func subscribe(_ handler: @escaping ([RunningAppInfo]) -> Void) -> HarborSubscription { broadcaster.subscribe(handler) }
}

public final class FakeAppController: AppControlling {
    public enum Call: Equatable {
        case open(String), activate(Int32), hide(Int32), unhide(Int32), quit(Int32, Bool)
        case openFiles([String], String), openFile(String), reveal(String)
    }
    public private(set) var calls: [Call] = []
    public var installedPaths: [String: String]
    public var openError: Error?
    public init(installedPaths: [String: String] = [:]) { self.installedPaths = installedPaths }
    public func open(_ app: AppReference) async throws {
        if let openError { throw openError }
        calls.append(.open(app.key))
    }
    public func activate(processID: Int32) { calls.append(.activate(processID)) }
    public func hide(processID: Int32) { calls.append(.hide(processID)) }
    public func unhide(processID: Int32) { calls.append(.unhide(processID)) }
    public func quit(processID: Int32, force: Bool) { calls.append(.quit(processID, force)) }
    public func open(files: [String], with app: AppReference) async throws { calls.append(.openFiles(files, app.key)) }
    public func openFile(_ path: String) { calls.append(.openFile(path)) }
    public func revealInFinder(_ path: String) { calls.append(.reveal(path)) }
    public func path(for app: AppReference) -> String? { app.path ?? installedPaths[app.key] }
}

public final class FakeBadgeService: BadgeProviding {
    private let broadcaster: Broadcaster<([String: String], Set<String>)>
    public var badges: [String: String] { broadcaster.latest?.0 ?? [:] }
    public var attention: Set<String> { broadcaster.latest?.1 ?? [] }
    public init(badges: [String: String] = [:], attention: Set<String> = []) { broadcaster = Broadcaster(initial: (badges, attention)) }
    public func set(badges: [String: String], attention: Set<String> = []) { broadcaster.publish((badges, attention)) }
    public func subscribe(_ handler: @escaping ([String: String], Set<String>) -> Void) -> HarborSubscription {
        broadcaster.subscribe { handler($0.0, $0.1) }
    }
}

public final class FakeNowPlayingService: NowPlayingProviding {
    private let broadcaster: Broadcaster<NowPlayingInfo?>
    public private(set) var commands: [MediaCommand] = []
    public private(set) var seeks: [TimeInterval] = []
    public var nowPlaying: NowPlayingInfo? { broadcaster.latest ?? nil }
    public init(_ info: NowPlayingInfo? = nil) { broadcaster = Broadcaster(initial: .some(info)) }
    public func set(_ info: NowPlayingInfo?) { broadcaster.publish(info) }
    public func subscribe(_ handler: @escaping (NowPlayingInfo?) -> Void) -> HarborSubscription { broadcaster.subscribe(handler) }
    public func send(_ command: MediaCommand) {
        commands.append(command)
        guard var info = nowPlaying else { return }
        switch command {
        case .play: info.isPlaying = true
        case .pause: info.isPlaying = false
        case .togglePlayPause: info.isPlaying.toggle()
        case .nextTrack, .previousTrack: info.elapsed = 0
        case .toggleShuffle: info.isShuffling = !(info.isShuffling ?? false)
        }
        broadcaster.publish(info)
    }
    public func seek(to seconds: TimeInterval) { seeks.append(seconds) }

    public static let sample = NowPlayingInfo(title: "Low Tide", artist: "Marina Vale", album: "Harbor Lights", duration: 214,
                                              elapsed: 81, isPlaying: true, source: .appleMusic, bundleIdentifier: "com.apple.Music")
}

public final class FakeSystemStatsService: SystemStatsProviding {
    private let broadcaster: Broadcaster<SystemSnapshot>
    public var latest: SystemSnapshot? { broadcaster.latest }
    public init(_ snapshot: SystemSnapshot? = FakeSystemStatsService.sample) { broadcaster = Broadcaster(initial: snapshot) }
    public func set(_ s: SystemSnapshot) { broadcaster.publish(s) }
    public func subscribe(interval: TimeInterval, _ handler: @escaping (SystemSnapshot) -> Void) -> HarborSubscription { broadcaster.subscribe(handler) }

    public static let sample = SystemSnapshot(cpuUsage: 0.23, perCoreUsage: [0.3, 0.2, 0.25, 0.18], memoryUsed: 11_200_000_000,
                                              memoryTotal: 16_000_000_000, memoryPressure: 0.32, diskUsed: 312_000_000_000,
                                              diskTotal: 494_000_000_000, networkInBytesPerSec: 1_250_000, networkOutBytesPerSec: 84_000,
                                              cpuTemperature: 48, batteryLevel: 0.82, isCharging: false)
}

public final class FakeWeatherService: WeatherProviding {
    public var report: WeatherReport?
    /// The city passed to the last `currentWeather` call.
    public private(set) var lastCity: String?
    public var error: Error?
    public init(report: WeatherReport? = FakeWeatherService.sample, error: Error? = nil) { self.report = report; self.error = error }
    public func currentWeather(unit: TemperatureUnit, city: String?) async throws -> WeatherReport {
        lastCity = city
        if let error { throw error }
        guard let report else { throw FakeServiceError.unavailable }
        return report
    }
    public static let sample = WeatherReport(locationName: "San Francisco", temperature: 18, apparentTemperature: 17, high: 21, low: 12,
                                             condition: .partlyCloudy)
}

public final class FakeCalendarService: CalendarProviding {
    public var authorization: PermissionState
    public var storedEvents: [CalendarEvent]
    private let changes = Broadcaster<Void>()
    public init(authorization: PermissionState = .granted, events: [CalendarEvent] = []) {
        self.authorization = authorization; self.storedEvents = events
    }
    public func requestAccess() async -> Bool { authorization == .granted }
    public func events(from: Date, to: Date) async throws -> [CalendarEvent] {
        guard authorization == .granted else { throw FakeServiceError.notAuthorized }
        return storedEvents.filter { $0.end >= from && $0.start <= to }.sorted { $0.start < $1.start }
    }
    public func subscribeToChanges(_ handler: @escaping () -> Void) -> HarborSubscription { changes.subscribe(replay: false) { handler() } }
    public func simulateChange() { changes.publish(()) }
}

public final class FakeFileStackService: FileStackProviding {
    public var entries: [String: [FileEntry]]
    private var broadcasters: [String: Broadcaster<[FileEntry]>] = [:]
    public init(entries: [String: [FileEntry]] = [:]) { self.entries = entries }
    public func contents(of stack: FileStack) throws -> [FileEntry] {
        FileStackSorter.sorted(entries[stack.path] ?? [], by: stack.sort, limit: stack.maxItems)
    }
    public func subscribe(to stack: FileStack, _ handler: @escaping ([FileEntry]) -> Void) -> HarborSubscription {
        let b = broadcasters[stack.path] ?? Broadcaster(initial: (try? contents(of: stack)) ?? [])
        broadcasters[stack.path] = b
        return b.subscribe(handler)
    }
    public func set(_ files: [FileEntry], for stack: FileStack) {
        entries[stack.path] = files
        broadcasters[stack.path]?.publish((try? contents(of: stack)) ?? [])
    }
}

public final class FakeTrashService: TrashProviding {
    private let broadcaster: Broadcaster<Bool>
    public private(set) var trashed: [String] = []
    public private(set) var openCount = 0
    public var isFull: Bool { broadcaster.latest ?? false }
    public init(isFull: Bool = false) { broadcaster = Broadcaster(initial: isFull) }
    public func subscribe(_ handler: @escaping (Bool) -> Void) -> HarborSubscription { broadcaster.subscribe(handler) }
    public func moveToTrash(_ paths: [String]) throws { trashed += paths; broadcaster.publish(true) }
    public func openTrash() { openCount += 1 }
    public func emptyTrash() async throws { trashed.removeAll(); broadcaster.publish(false) }
}

public final class FakeWindowService: WindowProviding {
    public var windowsByPID: [Int32: [WindowInfo]]
    public private(set) var focused: [UInt32] = []
    public private(set) var minimized: [UInt32] = []
    public private(set) var closed: [UInt32] = []
    public var thumbnailData: Data?
    public init(windows: [Int32: [WindowInfo]] = [:], thumbnailData: Data? = nil) { windowsByPID = windows; self.thumbnailData = thumbnailData }
    public func windows(forProcessID pid: Int32) -> [WindowInfo] { windowsByPID[pid] ?? [] }
    public func focus(_ window: WindowInfo) { focused.append(window.windowID) }
    public func minimize(_ window: WindowInfo) { minimized.append(window.windowID) }
    public func close(_ window: WindowInfo) {
        closed.append(window.windowID)
        windowsByPID[window.processID]?.removeAll { $0.windowID == window.windowID }
    }
    public var capturesWindowImages = true
    public func thumbnail(for window: WindowInfo, maxSize: CGSize) async -> Data? { capturesWindowImages ? thumbnailData : nil }
}

public final class FakeDisplayService: DisplayProviding {
    private let broadcaster: Broadcaster<[DisplayInfo]>
    public var displays: [DisplayInfo] { broadcaster.latest ?? [] }
    public init(_ displays: [DisplayInfo] = [FakeDisplayService.builtIn]) { broadcaster = Broadcaster(initial: displays) }
    public func set(_ d: [DisplayInfo]) { broadcaster.publish(d) }
    public func subscribe(_ handler: @escaping ([DisplayInfo]) -> Void) -> HarborSubscription { broadcaster.subscribe(handler) }
    public static let builtIn = DisplayInfo(id: "BUILTIN-0000", name: "Built-in Retina Display",
                                            frame: HarborRect(x: 0, y: 0, width: 1512, height: 982),
                                            visibleFrame: HarborRect(x: 0, y: 0, width: 1512, height: 949), isMain: true)
}

public final class FakeSystemDockController: SystemDockControlling {
    public private(set) var isSystemDockHidden: Bool
    public private(set) var restoreCount = 0
    public var error: Error?
    public init(hidden: Bool = false) { isSystemDockHidden = hidden }
    public func setSystemDockHidden(_ hidden: Bool) throws {
        if let error { throw error }
        isSystemDockHidden = hidden
    }
    public func restoreOriginalState() throws { restoreCount += 1; isSystemDockHidden = false }
}

public final class FakePermissionsService: PermissionsProviding {
    public var states: [SystemPermission: PermissionState]
    public private(set) var opened: [SystemPermission] = []
    public init(states: [SystemPermission: PermissionState] = [:]) { self.states = states }
    public func state(of permission: SystemPermission) -> PermissionState { states[permission] ?? .notDetermined }
    public func request(_ permission: SystemPermission) async -> PermissionState {
        if states[permission] == nil || states[permission] == .notDetermined { states[permission] = .granted }
        return states[permission] ?? .unknown
    }
    public func openSystemSettings(for permission: SystemPermission) { opened.append(permission) }
}

public final class FakeLaunchAtLogin: LaunchAtLoginControlling {
    public private(set) var isEnabled: Bool
    public init(enabled: Bool = false) { isEnabled = enabled }
    public func setEnabled(_ enabled: Bool) throws { isEnabled = enabled }
}

public final class InMemoryKeyValueStore: KeyValueStoring {
    public private(set) var values: [String: JSONValue]
    public init(_ values: [String: JSONValue] = [:]) { self.values = values }
    public func value(forKey key: String) -> JSONValue? { values[key] }
    public func set(_ value: JSONValue?, forKey key: String) { values[key] = value }
}

public enum FakeServiceError: Error, Equatable { case unavailable, notAuthorized }

public final class FakeHotKeyService: GlobalHotKeyRegistering {
    public private(set) var registered: [HotKeyCombo: () -> Void] = [:]
    /// Combos that fail with `alreadyTaken`.
    public var taken: Set<HotKeyCombo> = []
    public init() {}
    public func register(_ combo: HotKeyCombo, handler: @escaping () -> Void) throws -> HarborSubscription {
        if taken.contains(combo) || registered[combo] != nil { throw HotKeyError.alreadyTaken(combo.displayString) }
        registered[combo] = handler
        return HarborSubscription { [weak self] in self?.registered[combo] = nil }
    }
    /// Simulates a key press.
    public func press(_ combo: HotKeyCombo) { registered[combo]?() }
}
