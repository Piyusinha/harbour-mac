import SwiftUI
import HarborCore
import HarborSDK

/// The Agents tile opened (hover): the pixel characters on the left; on the
/// right, what needs you, Claude Code's tokens today with its top model, and
/// Codex's limits. Text is sized from the tile's height so it stays readable
/// in a one-row dock (52 pt) and grows in a two-row one.
struct AgentsExpandedStatus: View {
    @ObservedObject var model: ClaudeSessionsModel
    let size: WidgetSize
    let render: WidgetRenderInfo

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let font = max(9, min(13, h * 0.2))
            HStack(spacing: h * 0.14) {
                AgentPixelScene(model: model, reduceMotion: render.reduceMotion, floorColor: render.secondary.opacity(0.25))
                    .frame(width: h, height: h)
                VStack(alignment: .leading, spacing: h * 0.03) {
                    Text(statusLine)
                        .font(.system(size: font + 0.5, weight: .bold, design: .rounded))
                        .foregroundStyle(model.state.waitingCount > 0 ? Color.orange : render.primary)
                    usageLine(.claude, text: claudeText, font: font, icon: h * 0.24)
                    if size == .large || model.usage.claudeTokensToday == nil {
                        usageLine(.codex, text: codexText, font: font, icon: h * 0.24)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
            .padding(.trailing, h * 0.12)
            .frame(width: geo.size.width, height: h, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Agents")
    }

    private var statusLine: String {
        let w = model.state.waitingCount, k = model.state.workingCount
        if w > 0 { return w == 1 ? "1 needs you" : "\(w) need you" }
        if k > 0 { return k == 1 ? "1 working" : "\(k) working" }
        let done = model.state.sessions.values.filter { $0.state == .idle }.count
        return done > 0 ? "All done" : "No agents"
    }

    private var claudeText: String {
        let u = model.usage
        guard let today = u.claudeTokensToday else { return "—" }
        // "1.8M · Opus 82%": today's tokens and the model doing most of the work.
        guard let top = u.claudeModelsToday.first else { return AgentsPanel.compact(today) + " today" }
        let total = max(1, u.claudeModelsToday.reduce(0) { $0 + $1.tokens })
        let family = top.name.split(separator: " ").first.map(String.init) ?? top.name
        return "\(AgentsPanel.compact(today)) · \(family) \(Int((Double(top.tokens) / Double(total) * 100).rounded()))%"
    }

    private var codexText: String {
        let windows = model.usage.codexWindows
        guard !windows.isEmpty else {
            return model.usage.codexTokensToday.map { AgentsPanel.compact($0) + " today" } ?? "—"
        }
        return windows.map { "\($0.label == "Week" ? "wk" : $0.label.replacingOccurrences(of: " ", with: "")) \(Int($0.usedPercent.rounded()))%" }
            .joined(separator: " · ")
    }

    private func usageLine(_ agent: AgentKind, text: String, font: CGFloat, icon: CGFloat) -> some View {
        HStack(spacing: icon * 0.3) {
            AgentIcon(agent: agent, size: icon)
            Text(text).font(.system(size: font, weight: .medium).monospacedDigit()).foregroundStyle(render.secondary)
        }
    }
}
