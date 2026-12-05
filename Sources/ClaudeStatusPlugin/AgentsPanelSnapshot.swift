import AppKit
import SwiftUI
import HarborCore
import HarborSDK

/// Renders the Agents panel with sample sessions to PNG files, for design
/// review and documentation: `HARBOR_SNAPSHOT_AGENTS=/some/folder open Harbor.app`
/// (Harbor writes the images and quits; real sessions and configs are untouched).
public enum AgentsPanelSnapshot {
    @MainActor
    public static func render(into folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let socket = folder.appendingPathComponent("unused.sock").path

        // 1. Nothing yet: the connect screen (or "no agents running" when connected).
        let empty = ClaudeSessionsModel()
        var emptyUsage = AgentUsage(); emptyUsage.claudeTokensToday = 920_000
        emptyUsage.codexWindows = [.init(label: "5 h", usedPercent: 12, resetsAt: nil), .init(label: "Week", usedPercent: 41, resetsAt: nil)]
        write(AgentsPanel(model: empty, socketPath: socket), to: folder.appendingPathComponent("agents-empty.png"), usage: (empty, emptyUsage))

        // 2. Busy: a command to approve, a question, and other sessions.
        let model = ClaudeSessionsModel()
        let now = Date()
        func send(_ json: [String: Any]) {
            if let data = try? JSONSerialization.data(withJSONObject: json), let e = try? ClaudeHookEvent.parse(data) { model.apply(e) }
        }
        send(["hook_event_name": "PermissionRequest", "session_id": "a", "cwd": "/Users/me/code/payments-api", "tool_name": "Bash",
              "tool_input": ["command": "npm run test -- --coverage"], "harbor_agent": "codex", "harbor_request_id": "r1"])
        send(["hook_event_name": "PermissionRequest", "session_id": "b", "cwd": "/Users/me/code/website", "tool_name": "AskUserQuestion",
              "harbor_agent": "claude", "harbor_request_id": "r2",
              "tool_input": ["questions": [["question": "Which styling approach should I use for the new pricing page?", "multiSelect": false,
                                            "options": [["label": "Tailwind", "description": "Matches the rest of the site"],
                                                        ["label": "CSS modules", "description": "Scoped styles, no new dependency"]]]]]])
        send(["hook_event_name": "PreToolUse", "session_id": "c", "cwd": "/Users/me/code/mobile-app", "tool_name": "Edit", "harbor_agent": "claude"])
        send(["hook_event_name": "Stop", "session_id": "d", "cwd": "/Users/me/code/docs", "harbor_agent": "claude",
              "last_assistant_message": "Updated the install guide."])
        var usage = AgentUsage()
        usage.claudeTokensToday = 1_840_000
        usage.codexWindows = [.init(label: "5 h", usedPercent: 34, resetsAt: now.addingTimeInterval(7200)),
                              .init(label: "Week", usedPercent: 62, resetsAt: now.addingTimeInterval(300_000))]
        write(AgentsPanel(model: model, socketPath: socket), to: folder.appendingPathComponent("agents-busy.png"), usage: (model, usage))
        // 2b. A command to approve, on its own.
        let approve = ClaudeSessionsModel()
        if let data = try? JSONSerialization.data(withJSONObject: [
            "hook_event_name": "PermissionRequest", "session_id": "a", "cwd": "/Users/me/code/payments-api", "tool_name": "Bash",
            "tool_input": ["command": "npm run test -- --coverage"], "harbor_agent": "codex", "harbor_request_id": "r1"] as [String: Any]),
           let e = try? ClaudeHookEvent.parse(data) { approve.apply(e) }
        write(AgentsPanel(model: approve, socketPath: socket), to: folder.appendingPathComponent("agents-approve.png"), usage: (approve, usage))
        // 2c. The hover card.
        var full = usage
        full.claudeTokensMonth = 38_200_000
        full.claudeModelsToday = [("Opus 5.5", 1_510_000), ("Fable 5.2", 330_000)]
        full.codexTokensToday = 184_000
        write(AgentsHoverCard(model: model), to: folder.appendingPathComponent("agents-hover.png"), usage: (model, full))
        // 2d. The tile opened on hover, at its one-row dock size (3 units × 52 pt).
        let unit = 52.0
        let metrics = WidgetMetrics(unit: unit, size: .large, gap: 8)
        let info = WidgetRenderInfo(size: .large, metrics: metrics, tone: .dark, accent: .systemBlue)
        write(AgentsExpandedStatus(model: model, size: .large, render: info)
                .frame(width: metrics.width, height: metrics.height)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(white: 0.2))),
              to: folder.appendingPathComponent("agents-expanded.png"), usage: (model, full))
        // 3. Just sessions, nothing waiting.
        let calm = ClaudeSessionsModel()
        func sendCalm(_ json: [String: Any]) {
            if let data = try? JSONSerialization.data(withJSONObject: json), let e = try? ClaudeHookEvent.parse(data) { calm.apply(e) }
        }
        sendCalm(["hook_event_name": "PreToolUse", "session_id": "c", "cwd": "/Users/me/code/mobile-app", "tool_name": "Edit", "harbor_agent": "claude"])
        sendCalm(["hook_event_name": "UserPromptSubmit", "session_id": "e", "cwd": "/Users/me/code/payments-api", "harbor_agent": "codex"])
        sendCalm(["hook_event_name": "Stop", "session_id": "d", "cwd": "/Users/me/code/docs", "harbor_agent": "claude",
                  "last_assistant_message": "Updated the install guide."])
        write(AgentsPanel(model: calm, socketPath: socket), to: folder.appendingPathComponent("agents-calm.png"), usage: (calm, usage))
        NSApp.terminate(nil)
    }

    /// Draws through a real (offscreen) window so native controls render as on screen.
    @MainActor
    static func write<V: View>(_ view: V, to url: URL, usage: (ClaudeSessionsModel, AgentUsage)? = nil) {
        // Sample numbers only: freeze before the view appears (it would read real usage).
        if let (model, sample) = usage { model.usageFrozen = true; model.usage = sample }
        let framed = view
            .padding(16)
            .background(Color(white: 0.13))
            .environment(\.colorScheme, .dark)
        let host = NSHostingView(rootView: framed)
        host.appearance = NSAppearance(named: .darkAqua)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        host.displayIfNeeded()
        // Let SwiftUI finish a layout pass (scroll views size themselves late).
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        // The panel reads real usage on appear; show the sample numbers instead.

        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }
}
