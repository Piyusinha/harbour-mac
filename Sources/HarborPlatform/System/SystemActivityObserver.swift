import AppKit
import HarborCore

/// Feeds `ActivityMonitor.shared` from macOS: system sleep/wake, display sleep,
/// screen lock and fast user switching. Every poller in Harbor reads the monitor
/// (through `PollPolicy`) and stops while nobody can see the screen.
///
/// Notifications only, no polling. Idempotent: services call `startIfNeeded()`
/// when they first get a subscriber, so the app doesn't have to wire it up.
public final class SystemActivityObserver: @unchecked Sendable {
    public static let shared = SystemActivityObserver(monitor: .shared)

    private let monitor: ActivityMonitor
    private let lock = NSLock()
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    public init(monitor: ActivityMonitor) { self.monitor = monitor }

    deinit { observers.forEach { $0.0.removeObserver($0.1) } }

    public func startIfNeeded() {
        lock.lock(); defer { lock.unlock() }
        guard observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        let m = monitor
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ change: @escaping (inout ActivityState) -> Void) {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { _ in m.update(change) }
            observers.append((center, token))
        }
        on(workspace, NSWorkspace.willSleepNotification) { $0.isSystemAsleep = true }
        on(workspace, NSWorkspace.didWakeNotification) { $0.isSystemAsleep = false }
        on(workspace, NSWorkspace.screensDidSleepNotification) { $0.isDisplayAsleep = true }
        on(workspace, NSWorkspace.screensDidWakeNotification) { $0.isDisplayAsleep = false }
        on(workspace, NSWorkspace.sessionDidResignActiveNotification) { $0.isSessionActive = false }
        on(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { $0.isSessionActive = true }
        // Not public API constants, but stable for 15+ years and used widely.
        on(distributed, Notification.Name("com.apple.screenIsLocked")) { $0.isScreenLocked = true }
        on(distributed, Notification.Name("com.apple.screenIsUnlocked")) { $0.isScreenLocked = false }
    }
}

/// A repeating `DispatchSourceTimer` whose interval follows `PollPolicy`: it is
/// cancelled while paused, re-armed with tolerance when the interval changes, and
/// fires once immediately when it resumes (so data is fresh after wake or reveal).
///
/// All methods must be called on `queue`; the handler runs on `queue`.
public final class AdaptivePollTimer {
    private let queue: DispatchQueue
    private let handler: () -> Void
    private var timer: DispatchSourceTimer?
    public private(set) var interval: TimeInterval?

    public init(queue: DispatchQueue, handler: @escaping () -> Void) {
        self.queue = queue; self.handler = handler
    }

    deinit { timer?.cancel() }

    /// nil pauses. Same interval = no-op (no re-arm, no extra fire).
    public func set(interval newValue: TimeInterval?, fireNow: Bool = true) {
        guard newValue != interval else { return }
        timer?.cancel(); timer = nil
        interval = newValue
        guard let i = newValue else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        let leeway = DispatchTimeInterval.milliseconds(Int(PollPolicy.tolerance(for: i) * 1000))
        t.schedule(deadline: fireNow ? .now() : .now() + i, repeating: i, leeway: leeway)
        t.setEventHandler { [weak self] in self?.handler() }
        timer = t
        t.resume()
    }
}
