import Combine
import Foundation
import HarborCore

/// Main-actor view model that folds hook events into `ClaudeSessionsState`.
@MainActor
public final class ClaudeSessionsModel: ObservableObject {
    @Published public private(set) var state = ClaudeSessionsState()
    @Published public private(set) var lastEventAt: Date?
    @Published public private(set) var serverError: String?

    /// Called when a session starts waiting for the user.
    var onSessionNeedsInput: ((ClaudeSession) -> Void)?
    /// Called when the number of sessions waiting for input changes.
    var onWaitingCountChanged: ((Int) -> Void)?

    private let clock: HarborClock
    private var pruneTimer: Timer?

    public init(clock: HarborClock = SystemClock()) { self.clock = clock }

    func startPruning() {
        pruneTimer?.invalidate()
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.prune() }
        }
        RunLoop.main.add(t, forMode: .common)
        pruneTimer = t
    }

    func stop() {
        pruneTimer?.invalidate()
        pruneTimer = nil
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
    }

    func prune() {
        let waitingBefore = state.waitingCount
        state.prune(at: clock.now)
        if state.waitingCount != waitingBefore { onWaitingCountChanged?(state.waitingCount) }
    }

    func clearAll() {
        state = ClaudeSessionsState()
        onWaitingCountChanged?(0)
    }
}
