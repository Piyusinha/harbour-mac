import Foundation

/// A minimised window shown as a card in the dock's trailing section.
public struct MinimizedWindowReference: Codable, Hashable, Sendable {
    public var windowID: UInt32
    public var processID: Int32
    public var title: String
    /// The owning app (icon in the card's corner, accessibility label).
    public var app: AppReference

    public init(windowID: UInt32, processID: Int32, title: String, app: AppReference) {
        self.windowID = windowID; self.processID = processID; self.title = title; self.app = app
    }

    public init(window: WindowInfo, app: AppReference) {
        self.init(windowID: window.windowID, processID: window.processID, title: window.title, app: app)
    }

    /// Enough of a `WindowInfo` for `WindowProviding.focus(_:)` to restore it.
    public var window: WindowInfo {
        WindowInfo(windowID: windowID, processID: processID, title: title, frame: .zero, isMinimized: true, isOnScreen: false)
    }

    /// Stable dock-entry id, so cards keep their identity across refreshes.
    public var entryID: UUID { UUID.deterministic(from: "minimized:\(processID):\(windowID)") }
}

/// Which minimised windows the dock shows, and in what order.
///
/// macOS's Dock shows a window minimised with "Minimise windows into
/// application icon" off as a tile after the divider, before Trash, newest
/// last. Harbor does the same when `DockBehaviour.minimizeIntoIcon` is off.
/// Pure, so ordering and capping are unit tested.
public enum MinimizedWindowShelf {
    /// At most this many cards; the oldest are dropped first.
    public static let maxCards = 8

    public static func isEnabled(_ behaviour: DockBehaviour) -> Bool { !behaviour.minimizeIntoIcon }

    /// Minimised windows of `apps`, in app order then the app's window order.
    public static func references(apps: [RunningAppInfo], windows: (Int32) -> [WindowInfo]) -> [MinimizedWindowReference] {
        apps.flatMap { app in
            windows(app.processID).filter(\.isMinimized).map { MinimizedWindowReference(window: $0, app: app.reference) }
        }
    }

    /// Merges a fresh scan into the shown list: windows still minimised keep
    /// their place (titles refresh), newly minimised ones are appended, restored
    /// or closed ones disappear, and the list is capped at `limit` (oldest out).
    public static func merge(previous: [MinimizedWindowReference], current: [MinimizedWindowReference],
                             limit: Int = maxCards) -> [MinimizedWindowReference] {
        func key(_ r: MinimizedWindowReference) -> String { "\(r.processID):\(r.windowID)" }
        var fresh: [String: MinimizedWindowReference] = [:]
        var freshOrder: [String] = []
        for r in current where fresh[key(r)] == nil { fresh[key(r)] = r; freshOrder.append(key(r)) }
        var out: [MinimizedWindowReference] = []
        var placed = Set<String>()
        for r in previous {
            let k = key(r)
            if let updated = fresh[k], placed.insert(k).inserted { out.append(updated) }
        }
        for k in freshOrder where placed.insert(k).inserted { out.append(fresh[k]!) }
        return Array(out.suffix(max(0, limit)))
    }

    /// Where cards go in the apps row: just before Trash, or at the end.
    /// Returns the index and whether a divider has to be added in front of
    /// them (when no divider already separates them from the apps).
    public static func placement(in items: [DockItemContent]) -> (index: Int, needsDivider: Bool) {
        let index = items.lastIndex { $0.isTrash } ?? items.count
        let before = items[..<index]
        // A divider already ends the app section if one appears before the cards'
        // spot with only stacks/other trailing items in between.
        let hasDivider = before.contains { $0.isDivider }
        return (index, !hasDivider)
    }
}

/// Keeps the list of minimised windows current by polling `WindowProviding`
/// for the running apps, off the main thread, only while started.
///
/// Polling (default every 3 s, gated by `PollPolicy`) is used instead of per-app AXObservers to keep
/// the platform surface small; one AX query per running app per tick is cheap,
/// and `refreshSoon()` gives an immediate update after Harbor's own window
/// actions. Handlers are called on the monitor's queue.
public final class MinimizedWindowsMonitor: @unchecked Sendable {
    private let provider: WindowProviding
    private let queue: DispatchQueue
    private let interval: TimeInterval
    private let broadcaster = Broadcaster<[MinimizedWindowReference]>(initial: [])
    private let lock = NSLock()
    private var apps: [RunningAppInfo] = []
    private var timer: DispatchSourceTimer?
    private var timerInterval: TimeInterval?
    private var wanted = false
    private var shown: [MinimizedWindowReference] = []
    private let activity: ActivityMonitor
    private var activitySubscription: HarborSubscription?

    /// - Parameter activity: polling pauses while the user is away and slows down 5×
    ///   while every dock is hidden (each scan is an AX round trip per running app).
    public init(provider: WindowProviding, interval: TimeInterval = 3, activity: ActivityMonitor = .shared,
                queue: DispatchQueue = DispatchQueue(label: "app.harbor.minimized-windows", qos: .utility)) {
        self.provider = provider; self.interval = interval; self.queue = queue; self.activity = activity
    }

    deinit { timer?.cancel() }

    public var current: [MinimizedWindowReference] { broadcaster.latest ?? [] }
    public var isRunning: Bool { lock.lock(); defer { lock.unlock() }; return wanted }
    /// Current poll interval (nil while paused or stopped).
    public var pollInterval: TimeInterval? { lock.lock(); defer { lock.unlock() }; return timerInterval }

    public func subscribe(_ handler: @escaping ([MinimizedWindowReference]) -> Void) -> HarborSubscription {
        broadcaster.subscribe(handler)
    }

    /// The apps to scan (regular running apps).
    public func setApps(_ apps: [RunningAppInfo]) {
        lock.lock(); self.apps = apps; lock.unlock()
    }

    public func start() {
        lock.lock()
        let first = !wanted
        wanted = true
        lock.unlock()
        guard first else { return }
        activitySubscription = activity.subscribe { [weak self] _ in self?.reschedule() }
    }

    /// Stops polling and clears the list.
    public func stop() {
        activitySubscription = nil
        lock.lock(); wanted = false; let t = timer; timer = nil; timerInterval = nil; shown = []; lock.unlock()
        t?.cancel()
        broadcaster.publishIfChanged([])
    }

    /// Re-arms the timer for the current activity state (fires at once when it resumes).
    private func reschedule() {
        lock.lock(); defer { lock.unlock() }
        let next = wanted ? PollPolicy.interval(base: interval, activity: activity.state, whenHidden: .slowDown(factor: 5)) : nil
        guard next != timerInterval else { return }
        timer?.cancel(); timer = nil
        timerInterval = next
        guard let next else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: next, leeway: .milliseconds(Int(PollPolicy.tolerance(for: next) * 1000)))
        t.setEventHandler { [weak self] in
            guard let self, self.isRunning else { return }
            self.refresh()
        }
        t.resume()
        timer = t
    }

    /// Scans on the monitor's queue as soon as possible.
    public func refreshSoon(after delay: TimeInterval = 0.35) {
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.isRunning else { return }
            self.refresh()
        }
    }

    /// Scans now on the calling thread and publishes when the list changed.
    public func refresh() {
        lock.lock(); let apps = self.apps; let previous = shown; lock.unlock()
        let scanned = MinimizedWindowShelf.references(apps: apps, windows: provider.windows(forProcessID:))
        let merged = MinimizedWindowShelf.merge(previous: previous, current: scanned)
        lock.lock(); shown = merged; lock.unlock()
        broadcaster.publishIfChanged(merged)
    }
}
