import Foundation

/// Which coding agent a session belongs to. The hook script tags every event
/// (`harbor_agent`), so one socket serves Claude Code, Codex and others.
public enum AgentKind: String, Codable, Hashable, Sendable, CaseIterable {
    case claude, codex, gemini, other

    public init(tag: String?) { self = tag.flatMap(AgentKind.init(rawValue:)) ?? .claude }

    public var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .gemini: return "Gemini CLI"
        case .other: return "Agent"
        }
    }

    /// Bundle ids of the desktop apps whose icons represent the agent, best first.
    public var iconBundleIDs: [String] {
        switch self {
        case .claude: return ["com.anthropic.claudefordesktop"]
        case .codex: return ["com.openai.codex", "com.openai.chat"]
        case .gemini: return ["com.google.Chrome"]
        case .other: return []
        }
    }

    /// Fallback glyph when no app icon is installed.
    public var symbolName: String {
        switch self {
        case .claude: return "sparkle"
        case .codex: return "chevron.left.forwardslash.chevron.right"
        case .gemini: return "diamond"
        case .other: return "terminal"
        }
    }

    /// Only Claude Code takes answers to its questions through a hook.
    public var canAnswerQuestions: Bool { self == .claude }
}

/// One multiple-choice question from Claude Code's AskUserQuestion tool.
public struct AgentQuestion: Hashable, Sendable {
    public struct Option: Hashable, Sendable {
        public var label: String
        public var detail: String?
        public init(label: String, detail: String? = nil) { self.label = label; self.detail = detail }
    }
    public var question: String
    public var header: String?
    public var options: [Option]
    public var multiSelect: Bool
    public init(question: String, header: String? = nil, options: [Option], multiSelect: Bool = false) {
        self.question = question; self.header = header; self.options = options; self.multiSelect = multiSelect
    }
}

/// A request an agent is blocked on, waiting for Harbor's reply on the hook's
/// still-open socket connection (`requestID`).
public struct AgentPendingRequest: Hashable, Sendable {
    public var requestID: String
    public var toolName: String
    /// One line: the command, file or URL the tool would use.
    public var summary: String
    /// AskUserQuestion's questions (answered with their option labels).
    public var questions: [AgentQuestion]
    /// The tool input, echoed back with the answers (AskUserQuestion).
    public var toolInput: JSONValue?
    public var receivedAt: Date

    public init(requestID: String, toolName: String, summary: String, questions: [AgentQuestion] = [],
                toolInput: JSONValue? = nil, receivedAt: Date) {
        self.requestID = requestID; self.toolName = toolName; self.summary = summary
        self.questions = questions; self.toolInput = toolInput; self.receivedAt = receivedAt
    }

    public var isQuestion: Bool { !questions.isEmpty }

    /// Builds the request from a `PermissionRequest` hook event.
    public static func from(_ e: ClaudeHookEvent, requestID: String, at now: Date) -> AgentPendingRequest {
        let tool = e.toolName ?? "a tool"
        let input = e.raw["tool_input"]
        var questions: [AgentQuestion] = []
        if tool == "AskUserQuestion", case .object(let o)? = input, case .array(let qs)? = o["questions"] {
            for q in qs {
                guard case .object(let qo) = q, let text = qo["question"]?.stringValue else { continue }
                var options: [AgentQuestion.Option] = []
                if case .array(let os)? = qo["options"] {
                    for op in os {
                        if case .object(let oo) = op, let label = oo["label"]?.stringValue {
                            options.append(.init(label: label, detail: oo["description"]?.stringValue))
                        } else if let label = op.stringValue {
                            options.append(.init(label: label))
                        }
                    }
                }
                questions.append(AgentQuestion(question: text, header: qo["header"]?.stringValue, options: options,
                                               multiSelect: qo["multiSelect"]?.boolValue ?? false))
            }
        }
        return AgentPendingRequest(requestID: requestID, toolName: tool, summary: summary(tool: tool, input: input),
                                   questions: questions, toolInput: input, receivedAt: now)
    }

    /// "npm test", "Sources/App.swift", "https://…": the part of the input a person checks first.
    static func summary(tool: String, input: JSONValue?) -> String {
        guard case .object(let o)? = input else { return tool }
        for key in ["command", "file_path", "path", "url", "pattern", "query", "description", "prompt"] {
            if let v = o[key]?.stringValue, !v.isEmpty {
                let line = v.replacingOccurrences(of: "\n", with: " ")
                return line.count <= 200 ? line : String(line.prefix(199)) + "…"
            }
        }
        return tool
    }
}

/// The JSON a hook prints to answer a `PermissionRequest` (Claude Code and
/// Codex use the same shape; https://code.claude.com/docs/en/hooks).
public enum AgentReply {
    public static func allow() -> Data { encode(["behavior": .string("allow")]) }

    public static func deny(message: String = "Denied from the Harbor dock.") -> Data {
        encode(["behavior": .string("deny"), "message": .string(message)])
    }

    /// AskUserQuestion: allow with the original input plus
    /// `answers: {question text: chosen label}` (several labels joined by ", ").
    public static func answer(_ request: AgentPendingRequest, answers: [String: [String]]) -> Data {
        var input: [String: JSONValue] = [:]
        if case .object(let o)? = request.toolInput { input = o }
        var map: [String: JSONValue] = [:]
        for (question, labels) in answers where !labels.isEmpty { map[question] = .string(labels.joined(separator: ", ")) }
        input["answers"] = .object(map)
        return encode(["behavior": .string("allow"), "updatedInput": .object(input)])
    }

    static func encode(_ decision: [String: JSONValue]) -> Data {
        let root: JSONValue = .object(["hookSpecificOutput": .object([
            "hookEventName": .string("PermissionRequest"), "decision": .object(decision),
        ])])
        return (try? JSONEncoder().encode(root)) ?? Data("{}".utf8)
    }
}
