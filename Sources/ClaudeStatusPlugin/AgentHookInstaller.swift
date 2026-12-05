import Foundation
import HarborCore

/// Connects coding agents to Harbor: writes the hook script and merges hook
/// entries into each agent's own config (Claude Code: ~/.claude/settings.json;
/// Codex: ~/.codex/hooks.json), keeping every other hook and setting. Backs the
/// file up first; `disconnect` removes only Harbor's entries.
public enum AgentHookInstaller {
    public enum Agent: String, CaseIterable, Sendable {
        case claude, codex

        public var displayName: String { self == .claude ? "Claude Code" : "Codex" }

        /// The config file Harbor's hooks go into.
        public var configURL: URL {
            let home = URL(fileURLWithPath: NSHomeDirectory())
            switch self {
            case .claude: return home.appendingPathComponent(".claude/settings.json")
            case .codex:
                let base = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
                    ?? home.appendingPathComponent(".codex")
                return base.appendingPathComponent("hooks.json")
            }
        }

        /// Whether the agent looks installed (its folder exists).
        public var isInstalled: Bool { FileManager.default.fileExists(atPath: configURL.deletingLastPathComponent().path) }

        /// Events Harbor listens to. Codex has fewer.
        public var events: [String] {
            switch self {
            case .claude:
                return ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest",
                        "Notification", "Stop", "StopFailure", "SubagentStart", "SubagentStop", "PreCompact", "SessionEnd"]
            case .codex:
                return ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PermissionRequest", "Stop", "SessionEnd"]
            }
        }
    }

    /// Marks Harbor's hook commands so they can be found and removed again.
    public static let scriptName = "harbor-agent-hook.py"

    public static func scriptURL(socketPath: String) -> URL {
        URL(fileURLWithPath: socketPath).deletingLastPathComponent().appendingPathComponent(scriptName)
    }

    /// The hook command for an agent: python3 runs the script with the agent's name.
    static func command(scriptPath: String, agent: Agent) -> String {
        "/usr/bin/python3 " + shellQuote(scriptPath) + " " + agent.rawValue
    }

    static func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    // MARK: Status

    public static func isConnected(_ agent: Agent) -> Bool {
        guard let data = try? Data(contentsOf: agent.configURL),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let hooks = root["hooks"] as? [String: Any] else { return false }
        return hooks.values.contains { entry in containsHarbor(entry) }
    }

    static func containsHarbor(_ value: Any) -> Bool {
        if let s = value as? String { return s.contains(scriptName) }
        if let a = value as? [Any] { return a.contains(where: containsHarbor) }
        if let d = value as? [String: Any] { return d.values.contains(where: containsHarbor) }
        return false
    }

    // MARK: Connect / disconnect

    public enum InstallError: LocalizedError {
        case unreadable(String)
        public var errorDescription: String? {
            switch self { case .unreadable(let p): return "\(p) isn't valid JSON, so Harbor left it alone." }
        }
    }

    /// Saves the hook script, then adds Harbor's hooks to the agent's config.
    public static func connect(_ agent: Agent, socketPath: String, replyTimeout: Int = 300) throws {
        let script = scriptURL(socketPath: socketPath)
        try FileManager.default.createDirectory(at: script.deletingLastPathComponent(), withIntermediateDirectories: true)
        try hookScript(socketPath: socketPath).write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let updated = try merged(agent, existing: try? Data(contentsOf: agent.configURL),
                                 command: command(scriptPath: script.path, agent: agent), replyTimeout: replyTimeout)
        try write(updated, to: agent.configURL)
    }

    /// Rewrites the hook script with this version of Harbor's, when any agent uses it.
    public static func refreshScriptIfConnected(socketPath: String) {
        guard Agent.allCases.contains(where: isConnected) else { return }
        let script = scriptURL(socketPath: socketPath)
        let text = hookScript(socketPath: socketPath)
        if (try? String(contentsOf: script, encoding: .utf8)) == text { return }
        try? text.write(to: script, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    public static func disconnect(_ agent: Agent) throws {
        guard let data = try? Data(contentsOf: agent.configURL) else { return }
        try write(try removed(existing: data, configPath: agent.configURL.path), to: agent.configURL)
    }

    /// `existing` with Harbor's handler added to each event (replacing an older Harbor handler).
    static func merged(_ agent: Agent, existing: Data?, command: String, replyTimeout: Int) throws -> Data {
        var root: [String: Any] = [:]
        if let existing, !existing.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x09 || $0 == 0x0D }) {
            guard let parsed = (try? JSONSerialization.jsonObject(with: existing)) as? [String: Any] else {
                throw InstallError.unreadable(agent.configURL.path)
            }
            root = parsed
        }
        var hooks = (root["hooks"] as? [String: Any]) ?? [:]
        for event in agent.events {
            var groups = ((hooks[event] as? [Any]) ?? []).filter { !containsHarbor($0) }
            // Permission requests wait for your answer; everything else is fire-and-forget.
            let timeout = event == "PermissionRequest" ? replyTimeout : 5
            groups.append(["hooks": [["type": "command", "command": command, "timeout": timeout]]])
            hooks[event] = groups
        }
        root["hooks"] = hooks
        return try serialize(root)
    }

    static func removed(existing: Data, configPath: String) throws -> Data {
        guard var root = (try? JSONSerialization.jsonObject(with: existing)) as? [String: Any] else {
            throw InstallError.unreadable(configPath)
        }
        guard var hooks = root["hooks"] as? [String: Any] else { return existing }
        for (event, value) in hooks {
            let kept = ((value as? [Any]) ?? []).filter { !containsHarbor($0) }
            hooks[event] = kept.isEmpty ? nil : kept
        }
        root["hooks"] = hooks.isEmpty ? nil : hooks
        return try serialize(root)
    }

    static func serialize(_ root: [String: Any]) throws -> Data {
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return data + Data("\n".utf8)
    }

    /// Keeps one backup of the file as it was before Harbor first changed it.
    static func write(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let backup = url.appendingPathExtension("before-harbor")
        if fm.fileExists(atPath: url.path), !fm.fileExists(atPath: backup.path) {
            try fm.copyItem(at: url, to: backup)
        }
        try data.write(to: url, options: .atomic)
    }

    // MARK: Hook script

    /// The hook: forwards the event to Harbor's socket. For a permission request it
    /// waits for Harbor's answer and prints it (the agent applies it); with no
    /// answer it prints nothing and the agent asks in the terminal as usual. It
    /// never fails the agent: every error ends in exit 0.
    public static func hookScript(socketPath: String) -> String {
        let pySocket = socketPath.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return #"""
        #!/usr/bin/python3
        # Harbor agent hook: shows Claude Code / Codex sessions in the Harbor dock and lets
        # you answer permission prompts there. Written by Harbor; safe to delete.
        import json, os, socket, subprocess, sys

        SOCK = os.environ.get("HARBOR_SOCKET") or "\#(pySocket)"
        AGENT = sys.argv[1] if len(sys.argv) > 1 else "claude"
        WAIT_SECONDS = 290   # below the hook timeout Harbor registers (300 s)

        def trim(value, limit=4000):
            if isinstance(value, str):
                return value if len(value) <= limit else value[:limit] + "…"
            if isinstance(value, list):
                return [trim(v, limit) for v in value[:200]]
            if isinstance(value, dict):
                return {k: trim(v, limit) for k, v in value.items()}
            return value

        def host_app():
            # The .app the agent runs in (terminal, editor, desktop app): walk up the
            # process tree to the first ancestor inside an app bundle.
            pid = os.getppid()
            for _ in range(12):
                try:
                    out = subprocess.run(["/bin/ps", "-o", "ppid=,comm=", "-p", str(pid)],
                                         capture_output=True, text=True, timeout=1).stdout.strip()
                except Exception:
                    return ""
                parts = out.split(None, 1)
                if len(parts) < 2:
                    return ""
                if ".app/Contents/" in parts[1]:
                    return parts[1].split(".app/Contents/")[0] + ".app"
                pid = int(parts[0])
                if pid <= 1:
                    return ""
            return ""

        def main():
            try:
                event = json.loads(sys.stdin.read() or "{}")
            except Exception:
                return
            if not isinstance(event, dict) or not os.path.exists(SOCK):
                return
            event.pop("tool_response", None)          # can be huge; Harbor doesn't need it
            if event.get("tool_name") != "AskUserQuestion":
                event["tool_input"] = trim(event.get("tool_input"))
            event["harbor_agent"] = AGENT
            event["harbor_terminal"] = os.environ.get("__CFBundleIdentifier") or os.environ.get("TERM_PROGRAM") or ""
            if event.get("hook_event_name") in ("SessionStart", "UserPromptSubmit", "PermissionRequest") or not os.environ.get("__CFBundleIdentifier"):
                event["harbor_app_path"] = host_app()
            wants_reply = event.get("hook_event_name") == "PermissionRequest"
            event["harbor_wants_reply"] = wants_reply
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.settimeout(2)
            s.connect(SOCK)
            s.sendall((json.dumps(event) + "\n").encode("utf-8"))
            s.shutdown(socket.SHUT_WR)
            if not wants_reply:
                s.close()
                return
            s.settimeout(WAIT_SECONDS)
            reply = b""
            while True:
                chunk = s.recv(65536)
                if not chunk:
                    break
                reply += chunk
            s.close()
            text = reply.decode("utf-8", "replace").strip()
            if text:
                sys.stdout.write(text + "\n")

        try:
            main()
        except Exception:
            pass
        sys.exit(0)
        """#
    }
}
