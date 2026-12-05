import AppKit
import SwiftUI
import HarborCore
import HarborSDK

/// A no-compile extension: an executable script whose output is rendered with
/// declarative templates (see `ScriptWidgetView`). Inspired by BitBar/SwiftBar
/// plug-ins (MIT) — independent implementation.
@MainActor
final class ScriptExtension: HarborExtension, MonitoredExtension {
    let manifest: ExtensionManifest
    let folder: URL
    let scriptURL: URL
    let hostVersion: SemanticVersion
    private(set) var context: ExtensionContext?
    /// Failure and stderr reporting (set by the registry).
    var monitor: ExtensionMonitor?
    private var models: [UUID: ScriptWidgetModel] = [:]

    init(manifest: ExtensionManifest, folder: URL, hostVersion: SemanticVersion) throws {
        guard let url = ExtensionPaths.entryURL(folder: folder, entry: manifest.entry),
              FileManager.default.fileExists(atPath: url.path) else {
            throw ExtensionRegistryError.invalidExtension("script \"\(manifest.entry ?? "")\" not found in the extension folder")
        }
        self.manifest = manifest
        self.folder = folder
        self.scriptURL = url
        self.hostVersion = hostVersion
    }

    func activate(context: ExtensionContext) async throws {
        guard context.has(.runScript) else {
            throw ExtensionRegistryError.loadFailed("Permission to run scripts was not granted")
        }
        self.context = context
    }

    func deactivate() {
        models.values.forEach { $0.stop() }
        models.removeAll()
        context = nil
    }

    func makeWidgetView(kind: String, context: WidgetContext) -> AnyView? {
        guard let contribution = manifest.widget(kind: kind) else { return nil }
        let model: ScriptWidgetModel
        if let existing = models[context.instanceID] {
            model = existing
        } else {
            model = ScriptWidgetModel(runner: { [weak self] size, tone, config in
                guard let self, let ctx = self.context else { throw ExtensionRegistryError.loadFailed("Extension is not active") }
                let env = ExtensionPolicy.scriptEnvironment(manifest: self.manifest, size: size, tone: tone, kind: kind, configuration: config,
                                                            supportDirectory: ctx.supportDirectory.path, hostVersion: self.hostVersion,
                                                            base: ProcessInfo.processInfo.environment)
                let output: ScriptRunner.Output
                do {
                    output = try await ScriptRunner.runCapturing(script: self.scriptURL, workingDirectory: self.folder, environment: env)
                } catch let failure as ScriptRunner.Failure {
                    // Timeouts and crashes count towards "Stopped responding 3×".
                    let message = failure.errorDescription ?? "\(failure)"
                    switch failure {
                    case .timedOut: self.monitor?.failure(.scriptTimeout, message)
                    case .exit, .launch: self.monitor?.failure(.scriptCrash, message)
                    }
                    throw failure
                }
                if output.truncated {
                    self.monitor?.logLines("Output passed the \(ScriptRunner.maxOutputBytes / 1024) KB limit; the script was stopped and its output cut",
                                           level: .warning, source: .stderr)
                }
                if !output.stderr.isEmpty {
                    self.monitor?.logLines(String(decoding: output.stderr.prefix(16_384), as: UTF8.self), level: .warning, source: .stderr)
                }
                let parsed = try ScriptOutputParser.parse(output.stdout)
                // Status pills above app icons ("status" in the JSON output).
                for update in parsed.statuses { ctx.setStatus(update.status, forAppBundleID: update.bundleID) }
                return parsed
            }, refreshInterval: max(1, contribution.refreshInterval ?? 60))
            models[context.instanceID] = model
        }
        model.configuration = ExtensionPolicy.resolvedConfiguration(manifest: manifest, settings: context.extensionContext.settings,
                                                                    instance: context.instance.configuration)
        let instanceID = context.instanceID
        return AnyView(ScriptWidgetView(model: model, size: context.size, onTap: { [weak self] itemIndex in
            self?.tap(instanceID: instanceID, kind: kind, itemIndex: itemIndex)
        }))
    }

    /// Script dock items draw the manifest's symbol; taps and drops run the hooks.
    func makeDockItemView(kind: String, context: DockItemContext) -> AnyView? {
        guard let item = manifest.dockItems.first(where: { $0.kind == kind }) else { return nil }
        return AnyView(ExtensionDockItemIcon(manifest: manifest, item: item))
    }

    // MARK: Taps and drops (manifest "actions", SwiftBar-style bash=/href= in the output)

    func handleTap(kind: String, context: InteractionContext) {
        tap(instanceID: context.itemID, kind: kind, itemIndex: nil)
    }

    func handleDrop(urls: [URL], kind: String, context: InteractionContext) -> Bool {
        let paths = urls.filter(\.isFileURL).map(\.path)
        guard let invocation = ScriptInteraction.drop(paths: paths, actions: manifest.actions) else { return false }
        Task { await perform(invocation, instanceID: context.itemID, kind: kind, widget: context.widget) }
        return true
    }

    /// A tap from the tile itself (`itemIndex` = the tapped line) or from the dock (keyboard,
    /// VoiceOver, dock items). See `ScriptInteraction.tap` for the precedence.
    func tap(instanceID: UUID, kind: String, itemIndex: Int?) {
        switch ScriptInteraction.tap(output: models[instanceID]?.output, itemIndex: itemIndex, actions: manifest.actions) {
        case .openURL(let s):
            if let url = URL(string: s) { context?.open(url) }
        case .run(let invocation):
            Task { await perform(invocation, instanceID: instanceID, kind: kind, widget: nil) }
        case .none:
            break
        }
    }

    /// Runs a hook like a refresh (same environment, timeout and output caps) plus its
    /// arguments and `HARBOR_EVENT`, then re-runs the widget if asked. Never through a shell.
    private func perform(_ invocation: ScriptInvocation, instanceID: UUID, kind: String, widget: WidgetInstance?) async {
        // Same gate as the widget itself: no hooks without the runScript grant.
        guard let ctx = context, ctx.has(.runScript) else { return }
        let label = invocation.event == .drop ? "onDrop" : "onTap"
        guard let url = invocation.executableURL(folder: folder) else {
            monitor?.log(.error, source: .stderr, "\(label): '\(invocation.program)' is outside the extension folder")
            return
        }
        let model = models[instanceID]
        let configuration = model?.configuration
            ?? ExtensionPolicy.resolvedConfiguration(manifest: manifest, settings: ctx.settings, instance: widget?.configuration ?? [:])
        var env = ExtensionPolicy.scriptEnvironment(manifest: manifest, size: model?.size ?? widget?.size ?? .small, tone: model?.tone ?? .light,
                                                    kind: kind, configuration: configuration, supportDirectory: ctx.supportDirectory.path,
                                                    hostVersion: hostVersion, base: ProcessInfo.processInfo.environment)
        env.merge(invocation.environment) { _, new in new }
        do {
            let output = try await ScriptRunner.runCapturing(script: url, arguments: invocation.arguments, workingDirectory: folder, environment: env)
            if !output.stderr.isEmpty {
                monitor?.logLines(String(decoding: output.stderr.prefix(16_384), as: UTF8.self), level: .warning, source: .stderr)
            }
            if output.exitStatus != 0 {
                monitor?.log(.warning, source: .stderr, "\(label) exited with code \(output.exitStatus)")
            }
        } catch {
            // A failing hook is reported, but doesn't count towards "Stopped responding".
            monitor?.log(.error, source: .stderr, "\(label): " + ((error as? LocalizedError)?.errorDescription ?? "\(error)"))
        }
        if invocation.refreshAfter { await model?.refresh() }
    }
}

/// Runs the script on a timer while at least one view shows it and a dock is on
/// screen (`PollPolicy`, `.pause`): every refresh spawns a process, so nothing runs
/// while the dock is hidden, the screen is locked or the Mac sleeps. On return, a
/// stale widget refreshes at once and the timer resumes.
@MainActor
final class ScriptWidgetModel: ObservableObject {
    typealias Runner = (WidgetSize, WidgetTone, [String: JSONValue]) async throws -> ScriptWidgetOutput

    @Published private(set) var output: ScriptWidgetOutput?
    @Published private(set) var phase: WidgetPhase = .placeholder
    var configuration: [String: JSONValue] = [:]

    private let runner: Runner
    private let refreshInterval: TimeInterval
    private var timer: Timer?
    private var visibleViews = 0
    private var isRunning = false
    private(set) var size: WidgetSize = .small
    private(set) var tone: WidgetTone = .light
    private var lastRun: Date = .distantPast
    private var activity: HarborSubscription?
    private var dockOnScreen = ActivityMonitor.shared.state.isDockOnScreen

    init(runner: @escaping Runner, refreshInterval: TimeInterval) {
        self.runner = runner
        self.refreshInterval = refreshInterval
    }

    func appeared(size: WidgetSize, tone: WidgetTone) {
        let changed = size != self.size || tone != self.tone
        self.size = size; self.tone = tone
        visibleViews += 1
        if activity == nil {
            activity = ActivityMonitor.shared.subscribe { [weak self] _ in
                Task { @MainActor in
                    let visible = ActivityMonitor.shared.state.isDockOnScreen   // latest, not captured
                    self?.setDockOnScreen(visible)
                }
            }
        }
        updateTimer()
        if output == nil || changed { Task { await refresh() } }
    }

    func disappeared() {
        visibleViews = max(0, visibleViews - 1)
        if visibleViews == 0 { stop() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        activity = nil
    }

    private func setDockOnScreen(_ visible: Bool) {
        guard visible != dockOnScreen else { return }
        dockOnScreen = visible
        updateTimer()
        if visible, visibleViews > 0, Date().timeIntervalSince(lastRun) >= refreshInterval { Task { await refresh() } }
    }

    private func updateTimer() {
        let interval = PollPolicy.interval(base: refreshInterval, subscribers: visibleViews,
                                           activity: ActivityMonitor.shared.state, whenHidden: .pause)
        if interval == nil { timer?.invalidate(); timer = nil; return }
        guard timer == nil, let interval else { return }
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        t.tolerance = PollPolicy.tolerance(for: interval)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// A refresh asked for while one runs (a hook, a tap) runs once it ends, so it isn't lost.
    private var rerunRequested = false

    func refresh() async {
        guard !isRunning else { rerunRequested = true; return }
        isRunning = true
        lastRun = Date()
        defer {
            isRunning = false
            if rerunRequested {
                rerunRequested = false
                Task { @MainActor [weak self] in await self?.refresh() }
            }
        }
        if output == nil { phase = .loading }
        let next: WidgetPhase
        do {
            let out = try await runner(size, tone, configuration)
            // Most refreshes print the same thing: don't invalidate the widget for it.
            if output != out { output = out }
            if let err = out.error { next = .error(err) }
            else if let empty = out.empty { next = .empty(empty) }
            else if out.isEmpty { next = .empty("No output") }
            else { next = .ready }
        } catch {
            next = .error((error as? LocalizedError)?.errorDescription ?? String(describing: error))
        }
        if phase != next { phase = next }
    }
}
