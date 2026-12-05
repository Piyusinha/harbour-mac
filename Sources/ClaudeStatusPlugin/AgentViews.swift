import AppKit
import SwiftUI
import HarborCore
import HarborSDK

// MARK: - Icons

/// An agent's icon: its installed desktop app's icon (Claude, Codex), else a glyph.
struct AgentIcon: View {
    let agent: AgentKind
    let size: CGFloat

    private var appIcon: NSImage? {
        for id in agent.iconBundleIDs {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                return NSWorkspace.shared.icon(forFile: url.path)
            }
        }
        return nil
    }

    var body: some View {
        if let icon = appIcon {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: size, height: size)
        } else {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(Color.gray.opacity(0.35))
                .overlay(Image(systemName: agent.symbolName).font(.system(size: size * 0.48, weight: .semibold)).foregroundStyle(.white))
                .frame(width: size, height: size)
        }
    }
}

/// The Agents dock item: a dark squircle with the most urgent session's agent
/// icon. Orange ring + count: sessions waiting for you. Spinning blue arc: an
/// agent is working. A green tick: all done.
struct AgentsDockIcon: View {
    @ObservedObject var model: ClaudeSessionsModel

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let state = model.state
            let lead = state.ordered.first { $0.state != .ended }
            let agents = Array(Set(state.ordered.filter { $0.state != .ended }.map(\.agent))).sorted { $0.rawValue < $1.rawValue }
            ZStack {
                RoundedRectangle(cornerRadius: side * 0.225, style: .continuous)
                    .fill(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.08)], startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: side * 0.225, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                if agents.count > 1 {
                    // Two agents active: both icons, overlapping.
                    AgentIcon(agent: agents[0], size: side * 0.46).offset(x: -side * 0.11, y: -side * 0.06)
                    AgentIcon(agent: agents[1], size: side * 0.46).offset(x: side * 0.11, y: side * 0.08)
                } else if let lead {
                    AgentIcon(agent: lead.agent, size: side * 0.56)
                } else {
                    Image(systemName: "sparkles.rectangle.stack")
                        .font(.system(size: side * 0.4, weight: .semibold))
                        .foregroundStyle(LinearGradient(colors: [.orange, .pink], startPoint: .top, endPoint: .bottom))
                }
                ActivityRing(waiting: state.waitingCount > 0, working: state.workingCount > 0,
                             animate: model.isDockOnScreen, side: side)
            }
            .frame(width: side, height: side)
            .overlay(alignment: .topTrailing) {
                if state.waitingCount > 0 {
                    Text("\(state.waitingCount)")
                        .font(.system(size: max(10, side * 0.21), weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(minWidth: side * 0.34, minHeight: side * 0.34)
                        .background(Circle().fill(Color(red: 1, green: 0.42, blue: 0.0)))
                        .offset(x: side * 0.08, y: -side * 0.08)
                } else if state.workingCount == 0, state.sessions.values.contains(where: { $0.state == .idle }) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: side * 0.28, weight: .bold))
                        .foregroundStyle(.white, Color(red: 0.19, green: 0.78, blue: 0.35))
                        .offset(x: side * 0.06, y: -side * 0.06)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(Text("Agents"))
        .accessibilityValue(Text("\(model.state.waitingCount) waiting for you, \(model.state.workingCount) working"))
    }
}

/// A ring inside the icon's edge: orange and pulsing when an agent needs you,
/// a blue arc going round while one works.
private struct ActivityRing: View {
    let waiting: Bool
    let working: Bool
    let animate: Bool
    let side: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let moving = animate && !reduceMotion && (waiting || working)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            let inset = side * 0.07
            ZStack {
                if waiting {
                    RoundedRectangle(cornerRadius: side * 0.18, style: .continuous)
                        .strokeBorder(Color.orange.opacity(moving ? 0.55 + 0.45 * sin(t * 4) : 1), lineWidth: max(1.5, side * 0.05))
                } else if working {
                    Circle()
                        .trim(from: 0, to: 0.28)
                        .stroke(Color(red: 0.2, green: 0.6, blue: 1), style: StrokeStyle(lineWidth: max(1.5, side * 0.05), lineCap: .round))
                        .rotationEffect(.degrees(moving ? (t * 300).truncatingRemainder(dividingBy: 360) : 0))
                        .padding(inset)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Panel

/// The Agents panel (click the Agents tile). Built around one question, "does
/// anything need me?":
/// 1. Needs you: one big card per request, what the agent wants in plain view,
///    Allow (Return) / Deny (optionally with a note) / open the terminal.
///    Questions are a list of options to click, or your own answer.
/// 2. Sessions: one calm row each; click a row to go to its terminal.
/// 3. One quiet usage line. Setup lives in the ⋯ menu once connected.
struct AgentsPanel: View {
    @ObservedObject var model: ClaudeSessionsModel
    let socketPath: String
    var context: ExtensionContext?
    @State private var connected: [AgentHookInstaller.Agent: Bool] = [:]
    @State private var connectError: String?
    /// Which request is shown when several wait (one at a time keeps it calm).
    @State private var requestIndex = 0

    private var anyConnected: Bool { connected.values.contains(true) }

    var body: some View {
        let requests = model.state.pendingRequests
        let others = model.state.ordered.filter { s in !requests.contains { $0.session.id == s.id } }
        VStack(alignment: .leading, spacing: 12) {
            header
            if let error = model.serverError {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.red)
            }
            if !anyConnected && model.state.sessions.isEmpty {
                ConnectAgentsView(socketPath: socketPath, connected: $connected, error: $connectError)
            } else {
                if !requests.isEmpty {
                    let index = min(requestIndex, requests.count - 1)
                    let pair = requests[index]
                    HStack {
                        sectionTitle("Needs you")
                        Spacer()
                        if requests.count > 1 { pager(index: index, count: requests.count) }
                    }
                    RequestCard(model: model, session: pair.session, request: pair.request)
                        .id(pair.request.requestID)
                        .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                }
                if !others.isEmpty {
                    sectionTitle(requests.isEmpty ? "Sessions" : "Other sessions")
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(others) { SessionRow(model: model, session: $0) }
                        }
                    }
                    // Room for ~2 rows beside a request, ~7 on their own (the dock leaves ~420 pt).
                    .frame(maxHeight: requests.isEmpty ? 300 : 96)
                    .fixedSize(horizontal: false, vertical: true)
                }
                if requests.isEmpty && others.isEmpty { emptySessions }
                UsageLine(usage: model.usage)
            }
        }
        .padding(2)
        .frame(width: 360)
        .onAppear {
            refreshConnected()
            model.refreshUsage()
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            AgentPixelScene(model: model, reduceMotion: false, floorColor: .clear, showsCounts: false)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 0) {
                Text("Agents").font(.system(size: 16, weight: .bold))
                Text(headline).font(.callout).foregroundStyle(model.state.waitingCount > 0 ? .orange : .secondary)
            }
            Spacer()
            Menu {
                ForEach(AgentHookInstaller.Agent.allCases, id: \.self) { agent in
                    let on = connected[agent] ?? false
                    Button(on ? "Disconnect \(agent.displayName)" : "Connect \(agent.displayName)") { toggle(agent, !on) }
                        .disabled(!on && !agent.isInstalled)
                }
                if let context {
                    Divider()
                    let notify = context.setting("notify")?.boolValue ?? true
                    Toggle("Notify Me When an Agent Needs Me", isOn: Binding(get: { notify }, set: { value in
                        var all = context.settings
                        all["notify"] = .bool(value)
                        context.updateSettings(all)
                    }))
                }
                Divider()
                Button("Clear Finished Sessions") { model.clearFinished() }
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 17))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Connect agents, notifications")
        }
    }

    private func pager(index: Int, count: Int) -> some View {
        HStack(spacing: 6) {
            Button { withAnimation(.snappy) { requestIndex = max(0, index - 1) } } label: { Image(systemName: "chevron.left") }
                .disabled(index == 0)
            Text("\(index + 1) of \(count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Button { withAnimation(.snappy) { requestIndex = min(count - 1, index + 1) } } label: { Image(systemName: "chevron.right") }
                .disabled(index >= count - 1)
        }
        .buttonStyle(.borderless)
        .font(.caption.weight(.semibold))
    }

    private var headline: String {
        let w = model.state.waitingCount, k = model.state.workingCount
        if w > 0 { return w == 1 ? "1 agent needs you" : "\(w) agents need you" }
        if k > 0 { return k == 1 ? "1 agent working" : "\(k) agents working" }
        if model.state.sessions.isEmpty { return anyConnected ? "No agents running" : "Not connected" }
        return "All done"
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased()).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary).tracking(0.5)
    }

    private var emptySessions: some View {
        VStack(spacing: 6) {
            Text("Start Claude Code or Codex in a terminal. Its sessions, questions and permission prompts show up here.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }

    private func refreshConnected() {
        for agent in AgentHookInstaller.Agent.allCases { connected[agent] = AgentHookInstaller.isConnected(agent) }
    }

    private func toggle(_ agent: AgentHookInstaller.Agent, _ on: Bool) {
        do {
            if on { try AgentHookInstaller.connect(agent, socketPath: socketPath) } else { try AgentHookInstaller.disconnect(agent) }
            connectError = nil
        } catch { connectError = error.localizedDescription }
        refreshConnected()
    }

    static func compact(_ n: Int) -> String {
        switch n {
        case 1_000_000...: return String(format: "%.1fM", Double(n) / 1_000_000)
        case 1_000...: return String(format: "%.0fk", Double(n) / 1_000)
        default: return "\(n)"
        }
    }

    static func ago(_ date: Date, now: Date = Date()) -> String {
        let s = Int(now.timeIntervalSince(date))
        if s < 60 { return "now" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86_400 { return "\(s / 3600)h" }
        return "\(s / 86_400)d"
    }
}

/// First run: what this is, and one switch per agent.
struct ConnectAgentsView: View {
    let socketPath: String
    @Binding var connected: [AgentHookInstaller.Agent: Bool]
    @Binding var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connect your coding agents").font(.title3.weight(.semibold))
            Text("See what each session is doing, and approve commands or answer questions right here, without switching to the terminal.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(AgentHookInstaller.Agent.allCases, id: \.self) { agent in
                    HStack(spacing: 10) {
                        AgentIcon(agent: agent == .claude ? .claude : .codex, size: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(agent.displayName).font(.body.weight(.medium))
                            Text(agent.isInstalled ? (connected[agent] == true ? "Connected" : "Not connected") : "Not installed")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(get: { connected[agent] ?? false }, set: { set(agent, $0) }))
                            .toggleStyle(.switch).labelsHidden()
                            .disabled(!agent.isInstalled && connected[agent] != true)
                    }
                    .padding(.vertical, 8)
                    if agent != AgentHookInstaller.Agent.allCases.last { Divider() }
                }
            }
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.06)))
            Text("Harbor adds its hooks next to your own and keeps a backup of each config. New sessions show up here. For Codex, run /hooks once to trust them.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        }
    }

    private func set(_ agent: AgentHookInstaller.Agent, _ on: Bool) {
        do {
            if on { try AgentHookInstaller.connect(agent, socketPath: socketPath) } else { try AgentHookInstaller.disconnect(agent) }
            error = nil
        } catch let e { error = e.localizedDescription }
        connected[agent] = AgentHookInstaller.isConnected(agent)
    }
}

/// One request an agent is blocked on.
struct RequestCard: View {
    @ObservedObject var model: ClaudeSessionsModel
    let session: ClaudeSession
    let request: AgentPendingRequest
    @State private var noting = false
    @State private var note = ""
    @State private var picks: [String: Set<String>] = [:]
    @State private var custom: [String: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AgentIcon(agent: session.agent, size: 22)
                Text(session.displayName).font(.body.weight(.semibold)).lineLimit(1)
                Text("· \(session.agent.displayName)").font(.callout).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Text(AgentsPanel.ago(request.receivedAt)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if request.isQuestion && session.agent.canAnswerQuestions { questions } else { permission }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.07)))
        .overlay(alignment: .leading) {
            // A thin orange edge marks it as waiting, without shouting.
            RoundedRectangle(cornerRadius: 2).fill(Color.orange).frame(width: 3).padding(.vertical, 12)
        }
    }

    // MARK: Permission

    private var verb: String {
        switch request.toolName {
        case "Bash", "shell", "exec_command", "local_shell": return "Wants to run"
        case "Edit", "MultiEdit", "apply_patch": return "Wants to edit"
        case "Write": return "Wants to create"
        case "Read": return "Wants to read"
        case "WebFetch", "WebSearch": return "Wants to open"
        default: return "Wants to use \(request.toolName)"
        }
    }

    private var target: String {
        // Paths inside the project read better relative to it.
        if let cwd = session.cwd, request.summary.hasPrefix(cwd + "/") { return String(request.summary.dropFirst(cwd.count + 1)) }
        return request.summary
    }

    private var permission: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verb).font(.callout).foregroundStyle(.secondary)
            if request.summary != request.toolName {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(target).font(.system(size: 12.5, design: .monospaced)).textSelection(.enabled).lineLimit(4)
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.3)))
            }
            if noting {
                TextField("Tell \(session.agent.displayName) what to do instead", text: $note, axis: .vertical)
                    .textFieldStyle(.roundedBorder).lineLimit(1...3)
                    .onSubmit { model.deny(request, note: note) }
            }
            HStack(spacing: 8) {
                Button { model.allow(request) } label: {
                    Text("Allow").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryActionStyle(color: Color(red: 0.2, green: 0.72, blue: 0.36)))
                .keyboardShortcut(.defaultAction)
                Button {
                    if noting { model.deny(request, note: note) } else { model.deny(request, note: "") }
                } label: {
                    Text(noting ? "Deny with Note" : "Deny").frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryActionStyle(color: Color.primary.opacity(0.14), foreground: .primary))
            }
            HStack {
                Button(noting ? "Cancel note" : "Deny with a note…") { noting.toggle() }
                Spacer()
                Button("Answer in terminal") { model.answerInTerminal(request); AgentTerminalJump.open(session) }
            }
            .buttonStyle(.link).font(.caption)
        }
    }

    // MARK: Questions

    private var questions: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(request.questions, id: \.question) { q in
                VStack(alignment: .leading, spacing: 6) {
                    Text(q.question).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                    if q.multiSelect { Text("Choose any").font(.caption).foregroundStyle(.secondary) }
                    VStack(spacing: 4) {
                        ForEach(q.options, id: \.label) { option in optionRow(q, option) }
                    }
                    TextField("Or type your own answer", text: Binding(get: { custom[q.question] ?? "" },
                                                                        set: { custom[q.question] = $0 }))
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { if canSend { send() } }
                }
            }
            HStack(spacing: 8) {
                Button { send() } label: { Text("Send Answer").frame(maxWidth: .infinity) }
                    .buttonStyle(PrimaryActionStyle(color: .accentColor))
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSend)
                Button("Answer in terminal") { model.answerInTerminal(request); AgentTerminalJump.open(session) }
                    .buttonStyle(.link).font(.caption)
            }
        }
    }

    private func optionRow(_ q: AgentQuestion, _ option: AgentQuestion.Option) -> some View {
        let on = picks[q.question]?.contains(option.label) ?? false
        return Button {
            var set = q.multiSelect ? (picks[q.question] ?? []) : []
            if on && q.multiSelect { set.remove(option.label) } else { set.insert(option.label) }
            picks[q.question] = set
            if !q.multiSelect { custom[q.question] = "" }
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: on ? (q.multiSelect ? "checkmark.square.fill" : "largecircle.fill.circle")
                                     : (q.multiSelect ? "square" : "circle"))
                    .foregroundStyle(on ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(option.label).font(.callout.weight(.medium))
                    if let detail = option.detail, !detail.isEmpty {
                        Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func answers() -> [String: [String]] {
        var out: [String: [String]] = [:]
        for q in request.questions {
            let typed = (custom[q.question] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let chosen = q.options.map(\.label).filter { (picks[q.question] ?? []).contains($0) }
            out[q.question] = typed.isEmpty ? chosen : (q.multiSelect ? chosen + [typed] : [typed])
        }
        return out
    }

    private var canSend: Bool { answers().values.allSatisfy { !$0.isEmpty } }

    private func send() { model.answer(request, answers()) }
}

/// A large, filled action button that keeps its colour in inactive windows
/// (the dock panel isn't always key), dimmed when disabled.
struct PrimaryActionStyle: ButtonStyle {
    var color: Color
    var foreground: Color = .white
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(isEnabled ? foreground : foreground.opacity(0.5))
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isEnabled ? color : Color.primary.opacity(0.08)))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .contentShape(Rectangle())
    }
}

/// One session in the list: click to go to its terminal.
struct SessionRow: View {
    @ObservedObject var model: ClaudeSessionsModel
    let session: ClaudeSession
    @State private var hovering = false

    var body: some View {
        Button { AgentTerminalJump.open(session) } label: {
            HStack(spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    AgentIcon(agent: session.agent, size: 26)
                    Circle().fill(session.state.color).frame(width: 9, height: 9)
                        .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                        .offset(x: 2, y: 2)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.displayName).font(.body.weight(.medium)).lineLimit(1)
                    Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 6)
                Text(AgentsPanel.ago(session.updatedAt)).font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    .opacity(hovering ? 1 : 0.4)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Color.primary.opacity(0.07) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Go to the terminal")
        .accessibilityLabel("\(session.displayName), \(session.agent.displayName), \(status)")
        .accessibilityHint("Opens the terminal")
    }

    private var status: String {
        switch session.state {
        case .working:
            if let tool = session.currentTool { return "Running \(tool)" }
            if session.activeSubagents > 0 { return "\(session.activeSubagents) subagents working" }
            return "Working"
        case .waitingForInput: return "Waiting in the terminal"
        case .idle: return session.lastMessage.map { "Done · \($0)" } ?? "Done"
        case .ended: return "Ended"
        }
    }
}

/// One quiet line: Claude's tokens today, Codex's limits.
struct UsageLine: View {
    let usage: AgentUsage

    var body: some View {
        HStack(spacing: 12) {
            if let tokens = usage.claudeTokensToday {
                HStack(spacing: 5) {
                    AgentIcon(agent: .claude, size: 14)
                    Text("\(AgentsPanel.compact(tokens)) today").font(.caption.monospacedDigit())
                }
                .help("Claude Code tokens since midnight")
            }
            if !usage.codexWindows.isEmpty {
                HStack(spacing: 6) {
                    AgentIcon(agent: .codex, size: 14)
                    ForEach(usage.codexWindows, id: \.label) { w in
                        HStack(spacing: 3) {
                            Text(w.label).font(.caption2).foregroundStyle(.secondary)
                            let f = min(1, max(0, w.usedPercent / 100))
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.15))
                                Capsule().fill(w.usedPercent > 85 ? Color.red : w.usedPercent > 60 ? Color.orange : Color.green)
                                    .frame(width: max(f > 0 ? 3 : 0, 36 * f))
                            }
                            .frame(width: 36, height: 4)
                            Text("\(Int(w.usedPercent.rounded()))%").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .help(w.resetsAt.map { "Codex \(w.label) limit, resets \($0.formatted(.relative(presentation: .named)))" } ?? "")
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.secondary)
        .padding(.top, 2)
    }
}

/// Brings forward the app a session runs in (terminal, editor or desktop app),
/// then its window for this project when it can tell which one.
///
/// `NSRunningApplication.activate()` is ignored since macOS 14 when the caller
/// isn't the active app (the dock never is), so the app is opened through
/// LaunchServices, which activates the running instance, like a dock click.
enum AgentTerminalJump {
    /// `TERM_PROGRAM` values → bundle ids, for terminals that don't pass `__CFBundleIdentifier`.
    static let termPrograms: [String: String] = [
        "Apple_Terminal": "com.apple.Terminal", "iTerm.app": "com.googlecode.iterm2", "ghostty": "com.mitchellh.ghostty",
        "WarpTerminal": "dev.warp.Warp-Stable", "vscode": "com.microsoft.VSCode", "WezTerm": "com.github.wez.wezterm",
    ]

    static func appURL(for session: ClaudeSession) -> URL? {
        if let path = session.hostAppPath, FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
        if let tag = session.terminalBundleID {
            let id = termPrograms[tag] ?? tag
            if let running = NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.bundleURL { return running }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) { return url }
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal")
    }

    static func open(_ session: ClaudeSession) {
        guard let url = appURL(for: session) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config) { app, _ in
            guard let pid = app?.processIdentifier else { return }
            let hints = [session.displayName, session.cwd.map { ($0 as NSString).lastPathComponent }, session.agent == .codex ? "codex" : "claude"]
                .compactMap { $0?.lowercased() }.filter { !$0.isEmpty }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { raiseWindow(pid: pid, matching: hints) }
        }
    }

    /// Raises the app's window whose title mentions the project (needs Accessibility;
    /// without it the app still comes forward).
    static func raiseWindow(pid: pid_t, matching hints: [String]) {
        guard AXIsProcessTrusted(), !hints.isEmpty else { return }
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement], windows.count > 1 else { return }
        func title(_ w: AXUIElement) -> String {
            var t: CFTypeRef?
            AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &t)
            return (t as? String ?? "").lowercased()
        }
        // The first hint (project name) wins over the agent's name.
        for hint in hints {
            if let window = windows.first(where: { title($0).contains(hint) }) {
                AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
                AXUIElementPerformAction(window, kAXRaiseAction as CFString)
                return
            }
        }
    }
}

// MARK: - Hover card

/// Shown while the pointer rests on the Agents tile: what's running, and
/// usage at a glance. Click the tile for the full panel.
struct AgentsHoverCard: View {
    @ObservedObject var model: ClaudeSessionsModel

    var body: some View {
        let u = model.usage
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                AgentPixelScene(model: model, reduceMotion: false, floorColor: .clear, showsCounts: false)
                    .frame(width: 28, height: 28)
                Text("Agents").font(.system(size: 14, weight: .bold))
                Spacer()
                Text(sessionsLine).font(.caption).foregroundStyle(model.state.waitingCount > 0 ? .orange : .secondary)
            }
            Divider()
            section(.claude) {
                metric(u.claudeTokensToday.map { AgentsPanel.compact($0) } ?? "—", "today")
                metric(u.claudeTokensMonth.map { AgentsPanel.compact($0) } ?? "—", "month")
            } detail: {
                if !u.claudeModelsToday.isEmpty { ModelMixBar(models: u.claudeModelsToday) }
            }
            section(.codex) {
                metric(u.codexTokensToday.map { AgentsPanel.compact($0) } ?? "—", "today")
            } detail: {
                if !u.codexWindows.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(u.codexWindows, id: \.label) { LimitRow(window: $0) }
                    }
                }
            }
            Text("Tokens exclude cached re-reads. Click for sessions and answers.")
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .frame(width: 290)
        .onAppear { model.refreshUsage() }
    }

    private var sessionsLine: String {
        let w = model.state.waitingCount, k = model.state.workingCount
        let done = model.state.sessions.values.filter { $0.state == .idle }.count
        var parts: [String] = []
        if w > 0 { parts.append("\(w) need\(w == 1 ? "s" : "") you") }
        if k > 0 { parts.append("\(k) working") }
        if done > 0 { parts.append("\(done) done") }
        return parts.isEmpty ? "No sessions" : parts.joined(separator: " · ")
    }

    private func section<A: View, B: View>(_ agent: AgentKind, @ViewBuilder metrics: () -> A, @ViewBuilder detail: () -> B) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                AgentIcon(agent: agent, size: 18)
                Text(agent.displayName).font(.callout.weight(.semibold))
                Spacer()
                HStack(spacing: 10) { metrics() }
            }
            detail().padding(.leading, 26)
        }
    }

    private func metric(_ value: String, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(.callout.weight(.semibold).monospacedDigit())
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Today's tokens by model: one stacked bar and a legend ("Opus 5.5 82%").
private struct ModelMixBar: View {
    let models: [(name: String, tokens: Int)]
    static let colors: [Color] = [Color(red: 0.85, green: 0.47, blue: 0.34), Color(red: 0.95, green: 0.75, blue: 0.4),
                                  Color(red: 0.55, green: 0.6, blue: 0.95), Color.gray]

    var body: some View {
        let total = max(1, models.reduce(0) { $0 + $1.tokens })
        let top = Array(models.prefix(4))
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                HStack(spacing: 1.5) {
                    ForEach(Array(top.enumerated()), id: \.offset) { i, m in
                        Rectangle().fill(Self.colors[i % Self.colors.count])
                            .frame(width: max(2, (geo.size.width - CGFloat(top.count - 1) * 1.5) * CGFloat(m.tokens) / CGFloat(total)))
                    }
                }
            }
            .frame(height: 5)
            .clipShape(Capsule())
            HStack(spacing: 10) {
                ForEach(Array(top.enumerated()), id: \.offset) { i, m in
                    HStack(spacing: 4) {
                        Circle().fill(Self.colors[i % Self.colors.count]).frame(width: 6, height: 6)
                        Text("\(m.name) \(Int((Double(m.tokens) / Double(total) * 100).rounded()))%")
                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Models today")
    }
}

/// "5 h ▓▓░ 34% ↻ 2h".
private struct LimitRow: View {
    let window: AgentUsage.Window

    /// "45m", "2h", "4d" until the window resets.
    static func until(_ date: Date, now: Date = Date()) -> String {
        let s = max(0, Int(date.timeIntervalSince(now)))
        if s < 3600 { return "\(max(1, s / 60))m" }
        if s < 86_400 { return "\(s / 3600)h" }
        return "\(s / 86_400)d"
    }
    var body: some View {
        let f = min(1, max(0, window.usedPercent / 100))
        HStack(spacing: 6) {
            Text(window.label).font(.caption2).foregroundStyle(.secondary).frame(width: 32, alignment: .leading)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.15))
                Capsule().fill(window.usedPercent > 85 ? Color.red : window.usedPercent > 60 ? Color.orange : Color.green)
                    .frame(width: max(f > 0 ? 3 : 0, 100 * f))
            }
            .frame(width: 100, height: 5)
            Text("\(Int(window.usedPercent.rounded()))%").font(.caption2.monospacedDigit()).frame(width: 30, alignment: .trailing)
            if let reset = window.resetsAt, reset > Date() {
                Text("↻ " + Self.until(reset)).font(.caption2.monospacedDigit()).foregroundStyle(.tertiary).lineLimit(1)
                    .help("Resets \(reset.formatted(date: .abbreviated, time: .shortened))")
            }
        }
    }
}
