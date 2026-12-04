import Foundation

/// What Harbor knows about whether anyone can see the dock right now. Background
/// work (polling, sampling, per-second redraws) asks this before waking the CPU.
///
/// Fed by `SystemActivityObserver` (HarborPlatform: sleep/wake, display sleep,
/// screen lock, fast user switching) and by each dock window (auto-hide).
public struct ActivityState: Equatable, Sendable {
    public var isSystemAsleep: Bool
    public var isDisplayAsleep: Bool
    public var isScreenLocked: Bool
    /// False while another user's session is in front (fast user switching).
    public var isSessionActive: Bool
    /// Revealed state per dock window (display id → revealed). Empty = no dock reported yet.
    public var dockRevealed: [String: Bool]

    public init(isSystemAsleep: Bool = false, isDisplayAsleep: Bool = false, isScreenLocked: Bool = false,
                isSessionActive: Bool = true, dockRevealed: [String: Bool] = [:]) {
        self.isSystemAsleep = isSystemAsleep; self.isDisplayAsleep = isDisplayAsleep
        self.isScreenLocked = isScreenLocked; self.isSessionActive = isSessionActive
        self.dockRevealed = dockRevealed
    }

    /// Someone could be looking at the screen.
    public var isUserPresent: Bool { !isSystemAsleep && !isDisplayAsleep && !isScreenLocked && isSessionActive }

    /// At least one dock is on screen (no dock reported yet counts as visible).
    public var isAnyDockRevealed: Bool { dockRevealed.isEmpty || dockRevealed.values.contains(true) }

    /// Widgets are actually visible: the user is present and a dock is revealed.
    public var isDockOnScreen: Bool { isUserPresent && isAnyDockRevealed }
}

/// How a poller behaves when the dock is auto-hidden.
public enum HiddenDockBehaviour: Sendable {
    /// Only matters while widgets are visible (stats, clocks, animations): pause.
    case pause
    /// Its result must be fresh the moment the dock reappears (badges, now playing):
    /// keep polling, slowed down by this factor.
    case slowDown(factor: Double)
    /// Unrelated to the dock's visibility (extension refresh, pruning): unchanged.
    case keep
}

/// Pure scheduling policy shared by every timer in Harbor.
public enum PollPolicy {
    /// The interval a poller should use now, or nil to stop it.
    /// - Parameters:
    ///   - base: interval while the dock is on screen.
    ///   - subscribers: number of consumers; nothing to do without one.
    ///   - activity: current activity state. Nothing runs while the user is away
    ///     (sleep, display asleep, screen locked, another session in front).
    public static func interval(base: TimeInterval, subscribers: Int = 1, activity: ActivityState,
                                whenHidden: HiddenDockBehaviour) -> TimeInterval? {
        guard subscribers > 0, base > 0, activity.isUserPresent else { return nil }
        if activity.isAnyDockRevealed { return base }
        switch whenHidden {
        case .pause: return nil
        case .slowDown(let factor): return base * max(1, factor)
        case .keep: return base
        }
    }

    /// Timer tolerance (leeway) for an interval: 10 %, at least 50 ms, at most 5 s.
    /// Lets macOS coalesce Harbor's wake-ups with other timers.
    public static func tolerance(for interval: TimeInterval) -> TimeInterval {
        min(5, max(0.05, interval * 0.1))
    }

    /// Steady-state wake-ups per minute for a set of intervals (nil = paused).
    public static func wakeUpsPerMinute(_ intervals: [TimeInterval?]) -> Double {
        intervals.reduce(0) { sum, i in
            guard let i, i > 0 else { return sum }
            return sum + 60 / i
        }
    }
}

/// Process-wide activity state with change-only delivery. Updates come from any
/// thread; handlers run on the updating thread, outside the lock.
public final class ActivityMonitor: @unchecked Sendable {
    public static let shared = ActivityMonitor()

    private let broadcaster: Broadcaster<ActivityState>

    public init(initial: ActivityState = ActivityState()) {
        broadcaster = Broadcaster(initial: initial)
    }

    public var state: ActivityState { broadcaster.latest ?? ActivityState() }

    /// Delivers the current state immediately, then every change (identical states are dropped).
    public func subscribe(_ handler: @escaping (ActivityState) -> Void) -> HarborSubscription {
        broadcaster.subscribe(handler)
    }

    /// Applies a mutation; publishes only if the state changed. Returns whether it did.
    @discardableResult
    public func update(_ mutate: (inout ActivityState) -> Void) -> Bool {
        // Held across delivery so concurrent updaters can't publish out of order.
        // Recursive: a handler may itself call `update`.
        lock.lock(); defer { lock.unlock() }
        var next = state
        mutate(&next)
        return broadcaster.publishIfChanged(next)
    }

    /// A dock window reports whether it is revealed; pass nil when the window closes.
    public func setDock(_ id: String, revealed: Bool?) {
        update { $0.dockRevealed[id] = revealed }
    }

    private let lock = NSRecursiveLock()
}
