import SwiftUI
import HarborCore

/// Main-actor mirror of `ActivityMonitor.shared` for widgets: whether a dock is
/// on screen and the user is present. Publishes only on change, so observing it
/// costs nothing in steady state.
@MainActor
final class WidgetActivity: ObservableObject {
    static let shared = WidgetActivity(monitor: .shared)

    /// A dock is revealed and the user is present: worth redrawing.
    @Published private(set) var isDockOnScreen: Bool
    /// The user is present (not asleep, locked or switched out), dock visible or not.
    @Published private(set) var isUserPresent: Bool
    private var subscription: HarborSubscription?

    init(monitor: ActivityMonitor) {
        let s = monitor.state
        isDockOnScreen = s.isDockOnScreen
        isUserPresent = s.isUserPresent
        // Hops to the main actor and applies the monitor's latest state (not the
        // captured one), so out-of-order hops can't leave a stale value behind.
        subscription = monitor.subscribe { [weak self, weak monitor] _ in
            Task { @MainActor in
                guard let monitor else { return }
                self?.apply(monitor.state)
            }
        }
    }

    private func apply(_ s: ActivityState) {
        if isDockOnScreen != s.isDockOnScreen { isDockOnScreen = s.isDockOnScreen }
        if isUserPresent != s.isUserPresent { isUserPresent = s.isUserPresent }
    }
}

/// A `TimelineView` schedule that fires on wall-clock boundaries of `interval`
/// (every second on the second, every minute on the minute) and can be paused.
///
/// Unlike `.periodic(from: Date(), by: 60)`, whose ticks sit at an arbitrary
/// offset (a minute display could lag by up to 59 s), entries are aligned. When
/// paused it yields only the start date: the view draws once and then sleeps,
/// with no timer at all. In `.lowFrequency` mode it never ticks faster than once a minute.
struct AlignedTimelineSchedule: TimelineSchedule {
    var interval: TimeInterval
    var paused: Bool

    init(every interval: TimeInterval, paused: Bool = false) {
        self.interval = max(interval, 1.0 / 60)
        self.paused = paused
    }

    struct Entries: Sequence, IteratorProtocol {
        var upcoming: Date?
        let step: TimeInterval?
        mutating func next() -> Date? {
            guard let date = upcoming else { return nil }
            if let step {
                // First entry is the start date; the rest sit on boundaries.
                let t = date.timeIntervalSinceReferenceDate
                upcoming = Date(timeIntervalSinceReferenceDate: (t / step).rounded(.down) * step + step)
            } else {
                upcoming = nil
            }
            return date
        }
    }

    func entries(from startDate: Date, mode: Mode) -> Entries {
        if paused { return Entries(upcoming: startDate, step: nil) }
        let step = mode == .lowFrequency ? max(60, interval) : interval
        return Entries(upcoming: startDate, step: step)
    }
}
