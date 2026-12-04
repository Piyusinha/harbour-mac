import Foundation

public enum FocusPhase: String, Codable, Hashable, Sendable {
    case focus, shortBreak, longBreak

    public var title: String {
        switch self { case .focus: return "Focus"; case .shortBreak: return "Short break"; case .longBreak: return "Long break" }
    }
    public var isBreak: Bool { self != .focus }
}

public struct FocusTimerConfiguration: Codable, Hashable, Sendable {
    public var focusDuration: TimeInterval
    public var shortBreakDuration: TimeInterval
    public var longBreakDuration: TimeInterval
    public var sessionsBeforeLongBreak: Int
    public var autoStartBreaks: Bool
    public var autoStartFocus: Bool

    public init(focusDuration: TimeInterval = 25 * 60, shortBreakDuration: TimeInterval = 5 * 60, longBreakDuration: TimeInterval = 15 * 60,
                sessionsBeforeLongBreak: Int = 4, autoStartBreaks: Bool = true, autoStartFocus: Bool = false) {
        self.focusDuration = max(1, focusDuration); self.shortBreakDuration = max(1, shortBreakDuration)
        self.longBreakDuration = max(1, longBreakDuration); self.sessionsBeforeLongBreak = max(1, sessionsBeforeLongBreak)
        self.autoStartBreaks = autoStartBreaks; self.autoStartFocus = autoStartFocus
    }

    public func duration(of phase: FocusPhase) -> TimeInterval {
        switch phase { case .focus: return focusDuration; case .shortBreak: return shortBreakDuration; case .longBreak: return longBreakDuration }
    }
}

/// A Pomodoro-style timer as a pure value type. Every mutating call takes `now`
/// so it can be driven by any `Clock` and tested deterministically.
public struct FocusTimer: Codable, Hashable, Sendable {
    public enum RunState: Codable, Hashable, Sendable {
        case idle
        case running(endsAt: Date)
        case paused(remaining: TimeInterval)
    }

    /// Emitted by `tick` when a phase finishes.
    public struct Transition: Equatable, Sendable {
        public var finished: FocusPhase
        public var next: FocusPhase
        public var autoStarted: Bool
    }

    public var configuration: FocusTimerConfiguration
    public private(set) var phase: FocusPhase = .focus
    public private(set) var runState: RunState = .idle
    /// Focus sessions completed in the current cycle (resets after a long break).
    public private(set) var completedInCycle: Int = 0
    /// Focus sessions completed since the last reset.
    public private(set) var totalCompleted: Int = 0

    public init(configuration: FocusTimerConfiguration = .init()) { self.configuration = configuration }

    public var isRunning: Bool { if case .running = runState { return true }; return false }
    public var phaseDuration: TimeInterval { configuration.duration(of: phase) }
    /// 1-based session number within the cycle ("Session 3 of 4").
    public var sessionNumber: Int { min(completedInCycle + (phase == .focus ? 1 : 0), configuration.sessionsBeforeLongBreak).clamped(to: 1...configuration.sessionsBeforeLongBreak) }

    public func remaining(at now: Date) -> TimeInterval {
        switch runState {
        case .idle: return phaseDuration
        case .paused(let r): return r
        case .running(let end): return max(0, end.timeIntervalSince(now))
        }
    }

    /// Fraction of the phase remaining, 1 → 0.
    public func fractionRemaining(at now: Date) -> Double { (remaining(at: now) / phaseDuration).clamped(to: 0...1) }

    public mutating func start(now: Date) {
        switch runState {
        case .idle: runState = .running(endsAt: now.addingTimeInterval(phaseDuration))
        case .paused(let r): runState = .running(endsAt: now.addingTimeInterval(r))
        case .running: break
        }
    }

    public mutating func pause(now: Date) {
        if case .running(let end) = runState { runState = .paused(remaining: max(0, end.timeIntervalSince(now))) }
    }

    public mutating func toggle(now: Date) { isRunning ? pause(now: now) : start(now: now) }

    /// Back to an idle focus phase at the start of a new cycle.
    public mutating func reset() {
        phase = .focus; runState = .idle; completedInCycle = 0; totalCompleted = 0
    }

    /// Ends the current phase early (does not count a skipped focus session).
    @discardableResult
    public mutating func skip(now: Date) -> Transition { advance(now: now, counted: false, endedAt: now) }

    /// Advances through any phases that ended by `now`. Returns the transitions
    /// that happened (normally zero or one).
    public mutating func tick(now: Date) -> [Transition] {
        var out: [Transition] = []
        while case .running(let end) = runState, end <= now, out.count < 8 {
            out.append(advance(now: now, counted: true, endedAt: end))
        }
        return out
    }

    private mutating func advance(now: Date, counted: Bool, endedAt: Date) -> Transition {
        let finished = phase
        let next: FocusPhase
        if finished == .focus {
            if counted { completedInCycle += 1; totalCompleted += 1 }
            next = completedInCycle >= configuration.sessionsBeforeLongBreak ? .longBreak : .shortBreak
        } else {
            if finished == .longBreak { completedInCycle = 0 }
            next = .focus
        }
        phase = next
        let auto = next.isBreak ? configuration.autoStartBreaks : configuration.autoStartFocus
        // Auto-started phases begin when the previous one ended, so a late tick doesn't drift.
        runState = auto ? .running(endsAt: endedAt.addingTimeInterval(configuration.duration(of: next))) : .idle
        return Transition(finished: finished, next: next, autoStarted: auto)
    }
}
