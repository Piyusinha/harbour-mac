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
        return AnyView(ScriptWidgetView(model: model, size: context.size, openURL: { [weak self] url in self?.context?.open(url) }))
    }
}

/// Runs the script on a timer while at least one view shows it.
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
    private var size: WidgetSize = .small
    private var tone: WidgetTone = .light

    init(runner: @escaping Runner, refreshInterval: TimeInterval) {
        self.runner = runner
        self.refreshInterval = refreshInterval
    }

    func appeared(size: WidgetSize, tone: WidgetTone) {
        let changed = size != self.size || tone != self.tone
        self.size = size; self.tone = tone
        visibleViews += 1
        if timer == nil {
            let t = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in
                Task { @MainActor in await self?.refresh() }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        if output == nil || changed { Task { await refresh() } }
    }

    func disappeared() {
        visibleViews = max(0, visibleViews - 1)
        if visibleViews == 0 { stop() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() async {
        guard !isRunning else { return }
        isRunning = true
        defer { isRunning = false }
        if output == nil { phase = .loading }
        do {
            let out = try await runner(size, tone, configuration)
            output = out
            if let err = out.error { phase = .error(err) }
            else if let empty = out.empty { phase = .empty(empty) }
            else if out.isEmpty { phase = .empty("No output") }
            else { phase = .ready }
        } catch {
            phase = .error((error as? LocalizedError)?.errorDescription ?? String(describing: error))
        }
    }
}
