import AppKit
import SwiftUI
import HarborCore
import HarborSDK

/// Agents: what your coding agents (Claude Code, Codex) are doing, and a
/// place to answer them. Hooks send events to a local socket; permission
/// prompts and Claude's questions wait on their connection until you answer in
/// the dock panel (Allow / Deny / an option), or hand them back to the terminal.
///
/// Claude Code hooks pipe their JSON input to `harbor-hook.sh`, which writes it
/// to a Unix socket Harbor listens on. Events are folded into per-session state
/// (working / needs you / done) and shown in a widget (S/M/L) and an icon-sized
/// dock item with a badge. Off by default: add it from Discover, which asks for permission.
@MainActor
public final class ClaudeStatusExtension: HarborExtension, HarborExtensionDefaults {
    /// Opt-in: offered in Settings › Extensions › Discover until you add it.
    public var isEnabledByDefault: Bool { false }

    public static let extensionID = "harbor.claude-status"
    public static let widgetKind = "sessions"
    public static let dockItemKind = "status"

    public let manifest: ExtensionManifest
    public let model = ClaudeSessionsModel()
    private let socketURL: URL
    private var server: UnixSocketServer?
    private var context: ExtensionContext?
    private var badgedApp: String?
    private var settingsSubscription: HarborSubscription?

    /// - Parameter socketURL: defaults to `~/Library/Application Support/Harbor/claude.sock`.
    public init(socketURL: URL? = nil) {
        self.socketURL = socketURL ?? JSONFileSettingsStore.defaultDirectory().appendingPathComponent("claude.sock")
        self.manifest = ExtensionManifest(
            id: Self.extensionID, name: "Agents", version: SemanticVersion(2, 0, 0), author: "Harbor",
            summary: "Claude Code and Codex sessions: what they're doing, their questions and permission prompts (answer them from the dock), and usage.",
            symbolName: "sparkles.rectangle.stack", runtime: .builtin,
            permissions: [.localSocket(name: "claude"), .notifications],
            widgets: [WidgetContribution(kind: Self.widgetKind, name: "Agent Sessions", summary: "Live status of your coding agents.",
                                         symbolName: "sparkles", sizes: [.small, .medium, .large], defaultSize: .large)],
            dockItems: [DockItemContribution(kind: Self.dockItemKind, name: "Agents", symbolName: "sparkles.rectangle.stack")],
            settings: [
                ConfigField(key: "notify", label: "Notify me when a session needs me", type: .toggle, defaultValue: .bool(true)),
                ConfigField(key: "badgeApp", label: "Show the waiting count on", type: .choice, defaultValue: .string("None"),
                            choices: ["None", "Terminal", "iTerm", "Ghostty", "Warp", "Visual Studio Code", "Cursor"],
                            help: "Puts a badge with the number of sessions waiting for you on that app's dock icon."),
            ])
    }

    static let badgeApps: [String: String] = [
        "Terminal": "com.apple.Terminal", "iTerm": "com.googlecode.iterm2", "Ghostty": "com.mitchellh.ghostty",
        "Warp": "dev.warp.Warp-Stable", "Visual Studio Code": "com.microsoft.VSCode", "Cursor": "com.todesktop.230313mzl4w4u92",
    ]

    public var socketPath: String { socketURL.path }

    public func activate(context: ExtensionContext) async throws {
        guard context.has(.localSocket(name: "claude")) else {
            throw NSError(domain: "Harbor", code: 1, userInfo: [NSLocalizedDescriptionKey: "Permission to receive local events was not granted"])
        }
        self.context = context
        let server = UnixSocketServer(path: socketURL.path)
        server.onLine = { [weak self] line in
            Task { @MainActor in self?.model.ingest(line) }
        }
        server.onRequestExpired = { [weak self] id in
            Task { @MainActor in self?.model.requestExpired(id) }
        }
        model.sendReply = { [weak server] id, data in server?.reply(to: id, with: data) ?? false }
        do {
            try server.start()
            model.setServerError(nil)
        } catch {
            model.setServerError((error as? LocalizedError)?.errorDescription ?? "\(error)")
            throw error
        }
        self.server = server
        // Connected agents run the hook script from Harbor's folder: keep it current.
        AgentHookInstaller.refreshScriptIfConnected(socketPath: socketURL.path)
        model.startPruning()
        model.startUsageUpdates()
        model.onSessionNeedsInput = { [weak self] session in
            guard let self, let ctx = self.context, ctx.setting("notify")?.boolValue == true else { return }
            ctx.notify(title: "\(session.displayName) needs you",
                       body: session.lastMessage ?? "\(session.agent.displayName) is waiting for your input. Answer it from the dock.")
        }
        model.onWaitingCountChanged = { [weak self] count in self?.updateBadge(count) }
        settingsSubscription = context.observeSettings { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.updateBadge(self.model.state.waitingCount)
            }
        }
        context.logger.info("Listening for Claude Code hooks on \(socketURL.path)", category: "claude")
    }

    public func deactivate() {
        server?.stop()
        server = nil
        model.sendReply = nil
        model.stop()
        model.stopUsageUpdates()
        if let app = badgedApp { context?.setBadge(nil, forAppBundleID: app) }
        badgedApp = nil
        settingsSubscription = nil
        context = nil
    }

    private func updateBadge(_ waiting: Int) {
        guard let ctx = context else { return }
        let choice = ctx.setting("badgeApp")?.stringValue ?? "None"
        let target = Self.badgeApps[choice]
        if let old = badgedApp, old != target { ctx.setBadge(nil, forAppBundleID: old) }
        badgedApp = target
        if let target { ctx.setBadge(waiting > 0 ? String(waiting) : nil, forAppBundleID: target) }
    }

    public func makeWidgetView(kind: String, context: WidgetContext) -> AnyView? {
        guard kind == Self.widgetKind else { return nil }
        return AnyView(ClaudeSessionsWidgetView(model: model, size: context.size))
    }

    public func makeDockItemView(kind: String, context: DockItemContext) -> AnyView? {
        guard kind == Self.dockItemKind else { return nil }
        return AnyView(AgentsDockIcon(model: model))
    }

    /// Only the icon-sized dock item uses a hover card; the widget opens in place
    /// on hover like the other widgets.
    public func makeHoverCard(kind: String, context: DockItemContext) -> AnyView? {
        guard kind == Self.dockItemKind else { return nil }
        return AnyView(AgentsHoverCard(model: model))
    }

    public func makeDockItemPanel(kind: String, context: DockItemContext) -> AnyView? {
        guard kind == Self.dockItemKind || kind == Self.widgetKind else { return nil }
        return AnyView(AgentsPanel(model: model, socketPath: socketURL.path, context: self.context))
    }

    public func performDockItemAction(kind: String, context: DockItemContext) {
        let choice = context.extensionContext.setting("badgeApp")?.stringValue ?? "None"
        let bundleID = Self.badgeApps[choice] ?? "com.apple.Terminal"
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
    }

    public func makeSettingsView(context: ExtensionContext) -> AnyView? {
        AnyView(AgentsPanel(model: model, socketPath: socketURL.path, context: context))
    }
}
