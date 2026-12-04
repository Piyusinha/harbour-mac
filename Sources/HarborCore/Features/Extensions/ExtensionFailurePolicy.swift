import Foundation

/// Something an extension did that counts towards "stopped responding".
public enum ExtensionFailureKind: String, Codable, CaseIterable, Hashable, Sendable {
    /// `activate(context:)` threw (or the runtime couldn't load it).
    case activation
    /// A script ran past its timeout and was killed.
    case scriptTimeout
    /// A script couldn't start, or exited non-zero without printing anything.
    case scriptCrash
    /// A web widget's WebKit content process died (crash, runaway memory, hang killed by WebKit).
    case webContentTerminated

    public var title: String {
        switch self {
        case .activation: return "Couldn't start"
        case .scriptTimeout: return "Script timed out"
        case .scriptCrash: return "Script failed"
        case .webContentTerminated: return "Web page crashed"
        }
    }
}

/// Counts failures per extension in a sliding window and decides when Harbor
/// turns an extension off ("Stopped responding 3×").
///
/// The numbers follow VS Code's `ExtensionHostCrashTracker` (MIT): three crashes
/// within five minutes stop automatic restarts. Harbor applies it per extension
/// rather than to one shared extension host, and persists the timestamps in
/// `ExtensionUserState` so a crash loop across Harbor launches is caught too.
public struct ExtensionFailurePolicy: Hashable, Sendable {
    /// Failures within `window` that turn the extension off.
    public var limit: Int
    /// Sliding window, in seconds.
    public var window: TimeInterval

    public init(limit: Int = 3, window: TimeInterval = 5 * 60) {
        self.limit = max(1, limit)
        self.window = max(1, window)
    }

    public static let standard = ExtensionFailurePolicy()

    /// Only third-party (folder) extensions are tracked: built-ins ship with Harbor
    /// and turning them off would take core widgets away.
    public static func tracks(isBuiltin: Bool) -> Bool { !isBuiltin }

    public struct Outcome: Hashable, Sendable {
        public var state: ExtensionUserState
        /// True when this failure turned the extension off.
        public var didStop: Bool
        /// Failures inside the window, including this one.
        public var count: Int
    }

    /// Failures still inside the window at `now`, oldest first.
    public func recentFailures(in state: ExtensionUserState, now: Date) -> [Date] {
        let cutoff = now.addingTimeInterval(-window)
        return state.recentFailures.filter { $0 > cutoff && $0 <= now.addingTimeInterval(1) }.sorted()
    }

    /// Records one failure at `now`. Reaching `limit` disables the extension and
    /// marks it as stopped; an extension that is already off is only counted.
    public func recording(failureAt now: Date, in state: ExtensionUserState) -> Outcome {
        var s = state
        var recent = recentFailures(in: state, now: now)
        recent.append(now)
        // Keep at most `limit` timestamps: older ones can't change the decision.
        if recent.count > limit { recent.removeFirst(recent.count - limit) }
        s.recentFailures = recent
        let shouldStop = recent.count >= limit && s.isEnabled
        if shouldStop {
            s.isEnabled = false
            s.stoppedResponding = true
        }
        return Outcome(state: s, didStop: shouldStop, count: recent.count)
    }

    /// The user re-enabled it: forget the failures and the stopped flag.
    public static func reenabled(_ state: ExtensionUserState) -> ExtensionUserState {
        var s = state
        s.isEnabled = true
        s.stoppedResponding = false
        s.recentFailures = []
        return s
    }

    /// The user switched it on or off themselves: the stopped flag no longer
    /// describes why it is off, and old failures shouldn't count against a fresh start.
    public static func userSetEnabled(_ enabled: Bool, _ state: ExtensionUserState) -> ExtensionUserState {
        var s = state
        s.isEnabled = enabled
        s.stoppedResponding = false
        if enabled { s.recentFailures = [] }
        return s
    }

    // MARK: Copy (design canvas, Extensions board E12)

    /// Status text (error pill message): "Stopped responding 3×".
    public var stoppedStatus: String { "Stopped responding \(limit)×" }

    /// Row note under the name: "Stopped responding 3 times, so Harbor turned it off".
    public var stoppedNote: String { "Stopped responding \(limit) times, so Harbor turned it off" }

    /// True if `status` is the auto-disable error produced by this policy.
    public func isStoppedStatus(_ status: ExtensionStatus) -> Bool {
        if case .error(let message) = status { return message == stoppedStatus }
        return false
    }
}
