import Combine
import Foundation
import HarborCore

/// Main-actor view model that folds hook events into `ClaudeSessionsState`.
@MainActor
public final class ClaudeSessionsModel: ObservableObject {
    @Published public private(set) var state = ClaudeSessionsState()
    @Published public private(set) var lastEventAt: Date?
    @Published public private(set) var serverError: String?
    /// A dock is on screen and the user is present: animations may run.
    @Published public private(set) var isDockOnScreen = ActivityMonitor.shared.state.isDockOnScreen

    /// Called when a session starts waiting for the user.
    var onSessionNeedsInput: ((ClaudeSession) -> Void)?
    /// Called when the number of sessions waiting for input changes.
    var onWaitingCountChanged: ((Int) -> Void)?

    private let clock: HarborClock
    private var pruneTimer: Timer?
    private var pruningEnabled = false
    private var activity: HarborSubscription?

    public init(clock: HarborClock = SystemClock()) {
        self.clock = clock
        activity = ActivityMonitor.shared.subscribe { [weak self] _ in
            Task { @MainActor in
                let visible = ActivityMonitor.shared.state.isDockOnScreen   // latest, not captured
                guard let self, self.isDockOnScreen != visible else { return }
                self.isDockOnScreen = visible
            }
        }
    }

    /// Prunes every 30 s (tolerance 5 s), only while there are sessions to prune.
    func startPruning() {
        pruningEnabled = true
        updatePruneTimer()
    }

    func stop() {
        pruningEnabled = false
        updatePruneTimer()
    }

    private func updatePruneTimer() {
        let wanted = pruningEnabled && !state.sessions.isEmpty
        if wanted, pruneTimer == nil {
            let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.prune() }
            }
            t.tolerance = 5
            RunLoop.main.add(t, forMode: .common)
            pruneTimer = t
        } else if !wanted, let t = pruneTimer {
            t.invalidate()
            pruneTimer = nil
        }
    }

    func setServerError(_ message: String?) { serverError = message }

    /// Feeds one raw line from the socket.
    func ingest(_ line: Data) {
        guard let event = try? ClaudeHookEvent.parse(line) else { return }
        apply(event)
    }

    func apply(_ event: ClaudeHookEvent) {
        let before = state.sessions[event.sessionID]?.state
        let waitingBefore = state.waitingCount
        state.apply(event, at: clock.now)
        lastEventAt = clock.now
        if let s = state.sessions[event.sessionID], s.state == .waitingForInput, before != .waitingForInput {
            onSessionNeedsInput?(s)
        }
        if state.waitingCount != waitingBefore { onWaitingCountChanged?(state.waitingCount) }
        updatePruneTimer()
    }

    func prune() {
        let waitingBefore = state.waitingCount
        var pruned = state
        pruned.prune(at: clock.now)
        // Assigning @Published always invalidates the views; most prunes change nothing.
        if pruned != state { state = pruned }
        if state.waitingCount != waitingBefore { onWaitingCountChanged?(state.waitingCount) }
        updatePruneTimer()
    }

    func clearAll() {
        state = ClaudeSessionsState()
        onWaitingCountChanged?(0)
        updatePruneTimer()
    }
}
