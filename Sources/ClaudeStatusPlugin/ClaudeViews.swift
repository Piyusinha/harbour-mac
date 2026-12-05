import AppKit
import SwiftUI
import HarborCore
import HarborSDK

extension ClaudeSessionState {
    var color: Color {
        switch self {
        case .working: return Color(red: 0.04, green: 0.52, blue: 1)
        case .waitingForInput: return Color(red: 1, green: 0.58, blue: 0)
        case .idle: return Color(red: 0.19, green: 0.82, blue: 0.35)
        case .ended: return Color.gray
        }
    }
    var symbol: String {
        switch self {
        case .working: return "ellipsis"
        case .waitingForInput: return "hand.raised.fill"
        case .idle: return "checkmark"
        case .ended: return "stop.fill"
        }
    }
}

/// Claude Code sessions widget: S = counts, M = two sessions, L = four sessions with messages.
struct ClaudeSessionsWidgetView: View {
    @ObservedObject var model: ClaudeSessionsModel
    /// The size it was added at; it draws at `render.size`, which is Small while
    /// a compact widget rests and its own size while open on hover.
    let size: WidgetSize
    private var drawnSize: WidgetSize { render.size }
    @Environment(\.harborWidget) private var render

    private var s: CGFloat { render.scale }
    private var sessions: [ClaudeSession] { model.state.ordered.filter { $0.state != .ended || drawnSize == .large } }

    var body: some View {
        Group {
            if let error = model.serverError {
                Color.clear.widgetPhase(.error(error))
            } else {
                // The pixel agents act out what's happening; M and L add the list.
                switch drawnSize {
                case .small:
                    AgentPixelScene(model: model, reduceMotion: render.reduceMotion, floorColor: render.secondary.opacity(0.25))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .medium, .large:
                    // What the tile opens to on hover (it rests at icon size like the
                    // other widgets): the characters, then status and usage.
                    AgentsExpandedStatus(model: model, size: drawnSize, render: render)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetBadge(model.state.waitingCount > 0 ? String(model.state.waitingCount) : nil)
    }

    private var header: some View {
        HStack(spacing: 4 * s) {
            Image(systemName: "sparkles").font(.system(size: 10 * s, weight: .bold)).foregroundStyle(Color(red: 0.85, green: 0.47, blue: 0.34))
            Text("Agents").font(.widgetText(10, weight: .semibold, scale: s)).foregroundStyle(render.secondary)
        }
    }

    private var small: some View {
        let waiting = model.state.waitingCount, working = model.state.workingCount
        return VStack(alignment: .leading, spacing: 2 * s) {
            header
            Spacer(minLength: 0)
            Text("\(waiting > 0 ? waiting : working)")
                .font(.widgetRounded(24, weight: .bold, scale: s))
                .foregroundStyle(waiting > 0 ? ClaudeSessionState.waitingForInput.color : render.primary)
                .contentTransition(.numericText())
            Text(waiting > 0 ? "need\(waiting == 1 ? "s" : "") you" : (working > 0 ? "working" : "all done"))
                .font(.widgetText(9.5, scale: s)).foregroundStyle(render.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func list(limit: Int, showMessage: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4 * s) {
            header
            ForEach(sessions.prefix(limit)) { session in
                HStack(alignment: .top, spacing: 6 * s) {
                    StatusDot(state: session.state, reduceMotion: render.reduceMotion, isVisible: model.isDockOnScreen).frame(width: 8 * s, height: 8 * s).padding(.top, 3 * s)
                    VStack(alignment: .leading, spacing: 1 * s) {
                        HStack(spacing: 4 * s) {
                            Text(session.displayName).font(.widgetText(10.5, weight: .semibold, scale: s)).lineLimit(1).foregroundStyle(render.primary)
                            Spacer(minLength: 2)
                            Text(detail(session)).font(.widgetText(9, weight: .medium, scale: s)).lineLimit(1).foregroundStyle(session.state.color)
                        }
                        if showMessage, let m = session.lastMessage {
                            Text(m).font(.widgetText(9, scale: s)).lineLimit(1).foregroundStyle(render.secondary)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
            if sessions.count > limit {
                Text("+\(sessions.count - limit) more").font(.widgetText(8.5, scale: s)).foregroundStyle(render.secondary)
            }
            Spacer(minLength: 0)
        }
    }

    private func detail(_ session: ClaudeSession) -> String {
        if session.state == .working, let tool = session.currentTool { return tool }
        if session.state == .working, session.activeSubagents > 0 { return "\(session.activeSubagents) agents" }
        return session.state.label
    }
}

/// A coloured dot that gently pulses while Claude is working.
///
/// The pulse is drawn by a 20 fps TimelineView that is paused unless the session is
/// working, motion is allowed and the dock is on screen. (A `repeatForever`
/// animation re-rendered at display rate, ran on while the dock was hidden, and
/// never stopped when the session went idle because it was only started in `onAppear`.)
struct StatusDot: View {
    let state: ClaudeSessionState
    let reduceMotion: Bool
    var isVisible: Bool = true

    static let pulseDuration: TimeInterval = 1.2

    var body: some View {
        let animating = state == .working && !reduceMotion && isVisible
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !animating)) { tl in
            let p = animating ? Self.progress(at: tl.date) : 0
            Circle()
                .fill(state.color)
                .overlay(Circle().stroke(state.color.opacity(0.5), lineWidth: 2).scaleEffect(1 + p).opacity(1 - p))
        }
        .accessibilityLabel(Text(state.label))
    }

    /// Ease-out progress 0 → 1 over one pulse.
    static func progress(at date: Date) -> Double {
        let t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: pulseDuration) / pulseDuration
        return 1 - (1 - t) * (1 - t)
    }
}

/// Icon-sized dock item: a squircle with the Claude spark and a waiting badge.
struct ClaudeDockItemView: View {
    @ObservedObject var model: ClaudeSessionsModel

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: side * 0.225, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.96, green: 0.6, blue: 0.45), Color(red: 0.8, green: 0.4, blue: 0.29)],
                                         startPoint: .top, endPoint: .bottom))
                    .overlay(Image(systemName: "sparkles").font(.system(size: side * 0.46, weight: .semibold)).foregroundStyle(.white))
                    .overlay(alignment: .bottom) {
                        if model.state.workingCount > 0 {
                            Capsule().fill(.white.opacity(0.85)).frame(width: side * 0.32, height: side * 0.06).padding(.bottom, side * 0.1)
                        }
                    }
                if model.state.waitingCount > 0 {
                    Text("\(model.state.waitingCount)")
                        .font(.system(size: max(10, side * 0.2), weight: .bold))
                        .foregroundStyle(.white)
                        .frame(minWidth: side * 0.32, minHeight: side * 0.32)
                        .background(Circle().fill(Color(red: 1, green: 0.23, blue: 0.19)))
                        .offset(x: side * 0.08, y: -side * 0.08)
                }
            }
            .frame(width: side, height: side)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(Text("Claude Code"))
        .accessibilityValue(Text("\(model.state.waitingCount) waiting, \(model.state.workingCount) working"))
    }
}

/// Settings page: how to connect Claude Code, plus live status.
struct ClaudeSetupView: View {
    let socketPath: String
    let context: ExtensionContext
    @ObservedObject var model: ClaudeSessionsModel
    @State private var savedScriptPath: String?

    private var scriptURL: URL {
        URL(fileURLWithPath: socketPath).deletingLastPathComponent().appendingPathComponent("harbor-hook.sh")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent("Socket", value: socketPath)
            LabeledContent("Sessions") {
                Text("\(model.state.sessions.count) tracked · last event \(model.lastEventAt.map { RelativeDateTimeFormatter().localizedString(for: $0, relativeTo: Date()) } ?? "never")")
                    .foregroundStyle(.secondary)
            }
            if let error = model.serverError {
                Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
            Text("1. Save the hook script. 2. Add the hooks to ~/.claude/settings.json (Copy Hooks JSON). 3. Start a new Claude Code session.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Save Hook Script") { saveScript() }
                Button("Copy Hooks JSON") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(ClaudeHookSetup.settingsJSON(scriptPath: scriptURL.path), forType: .string)
                }
                Button("Clear Sessions") { model.clearAll() }
            }
            if let saved = savedScriptPath { Text("Saved to \(saved)").font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func saveScript() {
        do {
            try ClaudeHookSetup.script(socketPath: socketPath).write(to: scriptURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
            savedScriptPath = scriptURL.path
        } catch {
            savedScriptPath = "Couldn't save: \(error.localizedDescription)"
        }
    }
}

/// Text of the hook script and the Claude Code settings snippet.
public enum ClaudeHookSetup {
    public static let events = AgentHookInstaller.Agent.claude.events

    public static func script(socketPath: String) -> String {
        // Single-quoted so no character in the path ($, `, ") is ever interpreted by the shell.
        let quoted = "'" + socketPath.replacingOccurrences(of: "'", with: "'\\''") + "'"
        return """
        #!/bin/sh
        # Forwards a Claude Code hook's JSON input to Harbor. Never blocks Claude:
        # exits 0 even when Harbor isn't running.
        SOCK="${HARBOR_SOCKET:-}"
        [ -n "$SOCK" ] || SOCK=\(quoted)
        [ -S "$SOCK" ] || exit 0
        PAYLOAD="$(cat)"
        if command -v nc >/dev/null 2>&1; then
          printf '%s\\n' "$PAYLOAD" | nc -U -w 1 "$SOCK" >/dev/null 2>&1
        else
          printf '%s\\n' "$PAYLOAD" | /usr/bin/python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.settimeout(1); s.connect(sys.argv[1]); s.sendall(sys.stdin.buffer.read())' "$SOCK" >/dev/null 2>&1
        fi
        exit 0
        """
    }

    public static func settingsJSON(scriptPath: String) -> String {
        // Quote the path: it usually contains "Application Support" (a space) and
        // Claude Code runs hook commands through a shell.
        let quoted = "'" + scriptPath.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let handler: [String: Any] = ["type": "command", "command": quoted, "timeout": 5]
        var hooks: [String: Any] = [:]
        for e in events { hooks[e] = [["hooks": [handler]]] }
        let root: [String: Any] = ["hooks": hooks]
        guard let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s.replacingOccurrences(of: "\\/", with: "/")
    }
}
