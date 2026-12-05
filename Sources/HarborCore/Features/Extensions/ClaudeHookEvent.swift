import Foundation

/// One event posted by a Claude Code hook (the hook's stdin JSON, forwarded
/// verbatim to Harbor's local socket by `harbor-hook.sh`).
///
/// Field names follow the Claude Code hooks reference
/// (https://code.claude.com/docs/en/hooks): every event carries `session_id`,
/// `transcript_path`, `cwd` and `hook_event_name`; events add their own fields
/// (`tool_name`, `prompt`, `message`, `notification_type`, `reason`, `source`,
/// `last_assistant_message`, `agent_type`, …). Unknown events and fields are
/// tolerated so new Claude Code versions don't break the plug-in.
public struct ClaudeHookEvent: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case sessionStart, userPromptSubmit, preToolUse, postToolUse, postToolUseFailure, permissionRequest
        case notification, stop, stopFailure, subagentStart, subagentStop, preCompact, sessionEnd
        case other(String)

        public init(_ name: String) {
            switch name {
            case "SessionStart": self = .sessionStart
            case "UserPromptSubmit": self = .userPromptSubmit
            case "PreToolUse": self = .preToolUse
            case "PostToolUse": self = .postToolUse
            case "PostToolUseFailure": self = .postToolUseFailure
            case "PermissionRequest": self = .permissionRequest
            case "Notification": self = .notification
            case "Stop": self = .stop
            case "StopFailure": self = .stopFailure
            case "SubagentStart": self = .subagentStart
            case "SubagentStop": self = .subagentStop
            case "PreCompact": self = .preCompact
            case "SessionEnd": self = .sessionEnd
            default: self = .other(name)
            }
        }
    }

    public var kind: Kind
    public var sessionID: String
    public var cwd: String?
    public var sessionTitle: String?
    public var toolName: String?
    public var prompt: String?
    public var message: String?
    public var notificationType: String?
    public var reason: String?
    public var source: String?
    public var lastAssistantMessage: String?
    public var agentType: String?
    /// Raw payload for consumers that need more.
    public var raw: [String: JSONValue]

    /// Added by Harbor's hook script / socket server (not Claude Code fields).
    public var agent: AgentKind { AgentKind(tag: raw["harbor_agent"]?.stringValue) }
    /// Set by the socket server when the hook waits for a reply on its connection.
    public var requestID: String? { raw["harbor_request_id"]?.stringValue }
    /// The terminal app the agent runs in (`__CFBundleIdentifier`), to jump back to it.
    public var terminalBundleID: String? { raw["harbor_terminal"]?.stringValue.flatMap { $0.isEmpty ? nil : $0 } }
    public var transcriptPath: String? { raw["transcript_path"]?.stringValue }
    /// The .app the agent runs in (from the process tree), to bring it forward.
    public var hostAppPath: String? { raw["harbor_app_path"]?.stringValue.flatMap { $0.hasSuffix(".app") ? $0 : nil } }

    public init(kind: Kind, sessionID: String, cwd: String? = nil, sessionTitle: String? = nil, toolName: String? = nil, prompt: String? = nil,
                message: String? = nil, notificationType: String? = nil, reason: String? = nil, source: String? = nil,
                lastAssistantMessage: String? = nil, agentType: String? = nil, raw: [String: JSONValue] = [:]) {
        self.kind = kind; self.sessionID = sessionID; self.cwd = cwd; self.sessionTitle = sessionTitle; self.toolName = toolName
        self.prompt = prompt; self.message = message; self.notificationType = notificationType; self.reason = reason
        self.source = source; self.lastAssistantMessage = lastAssistantMessage; self.agentType = agentType; self.raw = raw
    }

    public enum ParseError: Error, Equatable { case notJSONObject, missingField(String) }

    public static let maxSessionIDLength = 128
    public static let maxFieldLength = 4_096

    /// Parses one JSON object (one line on the socket).
    public static func parse(_ data: Data) throws -> ClaudeHookEvent {
        guard let obj = try? JSONSerialization.jsonObject(with: data), let dict = obj as? [String: Any] else {
            throw ParseError.notJSONObject
        }
        guard case .object(let raw) = JSONValue(any: dict) else { throw ParseError.notJSONObject }
        guard let name = raw["hook_event_name"]?.stringValue else { throw ParseError.missingField("hook_event_name") }
        guard let sid = raw["session_id"]?.stringValue, !sid.isEmpty, sid.count <= maxSessionIDLength else { throw ParseError.missingField("session_id") }
        // Socket input is untrusted: keep every string field bounded.
        func s(_ k: String) -> String? { raw[k]?.stringValue.map { $0.count <= maxFieldLength ? $0 : String($0.prefix(maxFieldLength)) } }
        return ClaudeHookEvent(kind: Kind(name), sessionID: sid, cwd: s("cwd"), sessionTitle: s("session_title"), toolName: s("tool_name"),
                               prompt: s("prompt"), message: s("message"), notificationType: s("notification_type"), reason: s("reason"),
                               source: s("source"), lastAssistantMessage: s("last_assistant_message"), agentType: s("agent_type"), raw: raw)
    }

    /// Splits a byte stream into newline-delimited JSON payloads; returns the
    /// complete lines and the unconsumed remainder.
    public static func splitLines(_ buffer: Data) -> (lines: [Data], remainder: Data) {
        var lines: [Data] = []
        var start = buffer.startIndex
        var i = buffer.startIndex
        while i < buffer.endIndex {
            if buffer[i] == 0x0A {
                let line = buffer[start..<i]
                if !line.allSatisfy({ $0 == 0x20 || $0 == 0x0D || $0 == 0x09 }) { lines.append(Data(line)) }
                start = buffer.index(after: i)
            }
            i = buffer.index(after: i)
        }
        return (lines, Data(buffer[start..<buffer.endIndex]))
    }
}

/// What a Claude Code session is doing right now.
public enum ClaudeSessionState: String, Codable, Hashable, Sendable, CaseIterable {
    /// Claude is generating or running tools.
    case working
    /// Claude is blocked on you (permission prompt, question, elicitation).
    case waitingForInput
    /// Claude finished its turn; your move.
    case idle
    /// The session ended.
    case ended

    public var label: String {
        switch self {
        case .working: return "Working"
        case .waitingForInput: return "Needs you"
        case .idle: return "Done"
        case .ended: return "Ended"
        }
    }

    /// Sort priority: sessions that need you first.
    public var priority: Int {
        switch self { case .waitingForInput: return 0; case .working: return 1; case .idle: return 2; case .ended: return 3 }
    }
}

public struct ClaudeSession: Hashable, Identifiable, Sendable {
    public var id: String
    public var cwd: String?
    public var title: String?
    public var state: ClaudeSessionState
    public var currentTool: String?
    public var lastMessage: String?
    public var startedAt: Date
    public var updatedAt: Date
    public var activeSubagents: Int
    public var agent: AgentKind = .claude
    /// A permission prompt or question waiting for an answer from Harbor.
    public var pending: AgentPendingRequest?
    public var terminalBundleID: String?
    public var transcriptPath: String?
    public var hostAppPath: String?

    public init(id: String, cwd: String? = nil, title: String? = nil, state: ClaudeSessionState = .idle, currentTool: String? = nil,
                lastMessage: String? = nil, startedAt: Date, updatedAt: Date, activeSubagents: Int = 0) {
        self.id = id; self.cwd = cwd; self.title = title; self.state = state; self.currentTool = currentTool
        self.lastMessage = lastMessage; self.startedAt = startedAt; self.updatedAt = updatedAt; self.activeSubagents = activeSubagents
    }

    /// A short display name: the custom title, else the project folder name.
    public var displayName: String {
        if let t = title, !t.isEmpty { return t }
        if let c = cwd, !c.isEmpty { return (c as NSString).lastPathComponent }
        return "Session " + String(id.prefix(6))
    }
}

/// Pure reducer that folds hook events into session state.
public struct ClaudeSessionsState: Hashable, Sendable {
    public private(set) var sessions: [String: ClaudeSession] = [:]
    /// Ended sessions are kept briefly so the user sees them finish.
    public var endedRetention: TimeInterval = 120
    /// Sessions with no events for this long are considered gone (crash, killed terminal).
    public var staleAfter: TimeInterval = 6 * 3600
    /// At most this many sessions are tracked; a flood of made-up session ids
    /// evicts the least recently updated ones instead of growing without bound.
    public var maxSessions = 64

    public init() {}

    /// Sessions sorted by urgency, then recency.
    public var ordered: [ClaudeSession] {
        sessions.values.sorted { a, b in
            a.state.priority != b.state.priority ? a.state.priority < b.state.priority : a.updatedAt > b.updatedAt
        }
    }

    public var waitingCount: Int { sessions.values.filter { $0.state == .waitingForInput }.count }
    /// Requests Harbor can answer right now.
    public var pendingRequests: [(session: ClaudeSession, request: AgentPendingRequest)] {
        ordered.compactMap { s in s.pending.map { (s, $0) } }
    }
    public var workingCount: Int { sessions.values.filter { $0.state == .working }.count }

    /// Notification types that mean "Claude is blocked on the user".
    public static let blockingNotificationTypes: Set<String> = [
        "permission_prompt", "elicitation_dialog", "elicitation_url_dialog", "agent_needs_input",
    ]

    public mutating func apply(_ e: ClaudeHookEvent, at now: Date) {
        if sessions[e.sessionID] == nil, sessions.count >= maxSessions,
           let oldest = sessions.values.min(by: { $0.updatedAt < $1.updatedAt }) {
            sessions[oldest.id] = nil
        }
        var s = sessions[e.sessionID] ?? ClaudeSession(id: e.sessionID, cwd: e.cwd, startedAt: now, updatedAt: now)
        if let cwd = e.cwd { s.cwd = cwd }
        if let t = e.sessionTitle { s.title = t }
        s.agent = e.agent
        if let term = e.terminalBundleID { s.terminalBundleID = term }
        if let path = e.transcriptPath { s.transcriptPath = path }
        if let app = e.hostAppPath { s.hostAppPath = app }
        s.updatedAt = now
        // Anything but a notification means the agent moved on: a request that was
        // waiting was answered in the terminal (or timed out).
        switch e.kind {
        case .notification, .permissionRequest: break
        default: s.pending = nil
        }
        switch e.kind {
        case .sessionStart:
            s.state = .idle; s.currentTool = nil
        case .userPromptSubmit:
            s.state = .working; s.currentTool = nil
            if let p = e.prompt { s.lastMessage = Self.truncate(p) }
        case .preToolUse:
            s.state = .working; s.currentTool = e.toolName
        case .postToolUse, .postToolUseFailure:
            s.state = .working; s.currentTool = nil
        case .permissionRequest:
            s.state = .waitingForInput
            if let tool = e.toolName { s.lastMessage = "Wants to use \(tool)" }
            if let id = e.requestID { s.pending = AgentPendingRequest.from(e, requestID: id, at: now) }
        case .notification:
            if let type = e.notificationType, Self.blockingNotificationTypes.contains(type) {
                s.state = .waitingForInput
            } else if e.notificationType == "idle_prompt" {
                s.state = .idle
            }
            if let m = e.message { s.lastMessage = Self.truncate(m) }
        case .stop, .stopFailure:
            s.state = .idle; s.currentTool = nil
            if let m = e.lastAssistantMessage { s.lastMessage = Self.truncate(m) }
        case .subagentStart:
            s.activeSubagents += 1
            if s.state != .waitingForInput { s.state = .working }
        case .subagentStop:
            s.activeSubagents = max(0, s.activeSubagents - 1)
        case .preCompact:
            s.state = .working; s.currentTool = "Compacting"
        case .sessionEnd:
            s.state = .ended; s.currentTool = nil; s.activeSubagents = 0
        case .other:
            break
        }
        sessions[e.sessionID] = s
    }

    /// Drops ended sessions after `endedRetention` and silent ones after `staleAfter`.
    public mutating func prune(at now: Date) {
        sessions = sessions.filter { _, s in
            let age = now.timeIntervalSince(s.updatedAt)
            if s.state == .ended { return age < endedRetention }
            return age < staleAfter
        }
    }

    public mutating func removeFinished() {
        sessions = sessions.filter { $0.value.state == .working || $0.value.state == .waitingForInput || $0.value.pending != nil }
    }

    /// Harbor answered (or handed back to the terminal): the agent carries on.
    public mutating func resolve(requestID: String, at now: Date) {
        guard let id = sessions.first(where: { $0.value.pending?.requestID == requestID })?.key else { return }
        sessions[id]?.pending = nil
        sessions[id]?.state = .working
        sessions[id]?.updatedAt = now
    }

    /// The hook gave up waiting (timeout): the agent asks in the terminal instead.
    public mutating func expire(requestID: String) {
        guard let id = sessions.first(where: { $0.value.pending?.requestID == requestID })?.key else { return }
        sessions[id]?.pending = nil
    }

    static func truncate(_ s: String, limit: Int = 140) -> String {
        let oneLine = s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return oneLine.count <= limit ? oneLine : String(oneLine.prefix(limit - 1)) + "…"
    }
}
