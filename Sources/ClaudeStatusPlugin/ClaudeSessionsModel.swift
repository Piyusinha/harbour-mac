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
    /// Sends an answer down a waiting hook's connection (nil: let the terminal ask).
    /// Returns false when the hook already gave up.
    var sendReply: ((String, Data?) -> Bool)?

    /// Tokens and limits, refreshed in the background while the plug-in runs.
    @Published public internal(set) var usage = AgentUsage()
    private var usageTimer: Timer?
    private var usageLoading = false
    /// Snapshots (README images) show sample usage, never the user's own files.
    var usageFrozen = false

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

    // MARK: Answering

    /// Approve the tool call the agent is waiting on.
    public func allow(_ request: AgentPendingRequest) { finish(request, with: AgentReply.allow()) }

    public func deny(_ request: AgentPendingRequest, note: String = "") {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        finish(request, with: trimmed.isEmpty ? AgentReply.deny() : AgentReply.deny(message: trimmed))
    }

    /// Drops sessions that are done or ended (working and waiting ones stay).
    public func clearFinished() {
        var next = state
        next.removeFinished()
        if next != state { state = next }
    }

    /// Answer AskUserQuestion with the chosen option labels per question.
    public func answer(_ request: AgentPendingRequest, _ answers: [String: [String]]) {
        finish(request, with: AgentReply.answer(request, answers: answers))
    }

    /// Hand the prompt back to the terminal (the hook prints nothing).
    public func answerInTerminal(_ request: AgentPendingRequest) { finish(request, with: nil) }

    private func finish(_ request: AgentPendingRequest, with reply: Data?) {
        let delivered = sendReply?(request.requestID, reply) ?? false
        let waitingBefore = state.waitingCount
        if delivered && reply != nil { state.resolve(requestID: request.requestID, at: clock.now) }
        else { state.expire(requestID: request.requestID) }
        if state.waitingCount != waitingBefore { onWaitingCountChanged?(state.waitingCount) }
    }

    /// The hook stopped waiting (timeout): the request is only answerable in the terminal now.
    func requestExpired(_ requestID: String) { state.expire(requestID: requestID) }

    // MARK: Usage

    func startUsageUpdates() {
        refreshUsage()
        guard usageTimer == nil else { return }
        let t = Timer(timeInterval: 120, repeats: true) { [weak self] _ in Task { @MainActor in self?.refreshUsage() } }
        t.tolerance = 20
        RunLoop.main.add(t, forMode: .common)
        usageTimer = t
    }

    func stopUsageUpdates() { usageTimer?.invalidate(); usageTimer = nil }

    /// Reads transcripts and logs off the main thread; skips while the dock is hidden.
    public func refreshUsage() {
        guard !usageLoading, isDockOnScreen, !usageFrozen else { return }
        usageLoading = true
        let transcripts = state.sessions.values.compactMap(\.transcriptPath)
        Task.detached(priority: .utility) { [weak self] in
            let fresh = AgentUsageReader.read(transcripts: transcripts)
            await MainActor.run {
                guard let self else { return }
                self.usageLoading = false
                if self.usage != fresh { self.usage = fresh }
            }
        }
    }

    func clearAll() {
        state = ClaudeSessionsState()
        onWaitingCountChanged?(0)
        updatePruneTimer()
    }
}
