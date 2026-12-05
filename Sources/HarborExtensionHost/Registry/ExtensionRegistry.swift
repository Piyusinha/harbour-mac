import AppKit
import SwiftUI
import UserNotifications
import HarborCore
import HarborSDK

/// Discovers, validates, loads and serves Harbor extensions.
///
/// Built-in widgets and third-party folder extensions go through the same
/// pipeline: manifest → `ManifestValidator` → `ExtensionStatusResolver`
/// (enabled? permissions granted? compatible?) → runtime loader → activation
/// with a permission-gated `ExtensionContext` → views on demand.
///
/// User state (enabled, grants, settings) is not stored here: it is read and
/// written through the injected closures so `HarborSettings` stays the single
/// persisted source of truth.
@MainActor
public final class ExtensionRegistry: ObservableObject, ExtensionHost {
    // MARK: Published state

    @Published public private(set) var records: [ExtensionRecord] = []
    /// Folders in the Extensions directory whose manifest couldn't be read.
    @Published public private(set) var brokenExtensions: [DiscoveredExtension] = []
    /// Bumped per extension on reload so widget views are recreated.
    @Published public private(set) var reloadGeneration: [String: Int] = [:]
    /// Example extensions shipped with Harbor (Discover tab).
    @Published public private(set) var examples: [DiscoveredExtension] = []
    /// Set for a Safe Mode session: folder extensions are paused (see `SafeModePolicy`).
    @Published public private(set) var safeModeReason: SafeModeReason?

    /// Per-extension log lines and reload toasts (developer mode).
    public let diagnostics = ExtensionDiagnostics()
    /// Called when the user leaves Safe Mode (e.g. reset the crash counter).
    public var safeModeEnded: (() -> Void)?

    public weak var hostDelegate: ExtensionHostDelegate?

    /// Watches extension folders and hot-reloads on change.
    public var developerMode: Bool = false {
        didSet {
            guard developerMode != oldValue else { return }
            updateWatching()
            developerModeChanged?(developerMode)
        }
    }

    /// Called when developer mode is toggled (persist it, e.g. `DockStore.setDeveloperMode`).
    public var developerModeChanged: ((Bool) -> Void)?

    /// Folder of bundled examples (e.g. `Harbor.app/Contents/Resources/Examples`).
    public var examplesDirectory: URL? {
        didSet { refreshExamples() }
    }

    public let supportDirectory: URL
    public let hostVersion: SemanticVersion
    public var extensionsDirectory: URL { supportDirectory.appendingPathComponent("Extensions", isDirectory: true) }
    public var dataDirectory: URL { supportDirectory.appendingPathComponent("ExtensionData", isDirectory: true) }

    // MARK: Dependencies

    private let services: ExtensionServices
    private let logger: HarborLogger
    private let stateProvider: (String) -> ExtensionUserState
    private let stateWriter: (String, ExtensionUserState) -> Void
    /// Settings of type `secret` live here (the Keychain), never in settings.json.
    private let secretStore: SecretStoring
    /// Secrets read so far, per extension (avoids a Keychain query per refresh).
    private var secretCache: [String: [String: String]] = [:]
    private let fileManager = FileManager.default
    private var validator: ManifestValidator { ManifestValidator(hostVersion: hostVersion) }
    private var resolver: ExtensionStatusResolver { ExtensionStatusResolver(validator: validator) }

    // MARK: Internal state

    private struct Entry {
        var manifest: ExtensionManifest
        var source: ExtensionSource
        var builtin: HarborExtension?
        var enabledByDefault: Bool
        var issues: [ManifestIssue]
    }

    private struct Active {
        var instance: HarborExtension
        var context: ExtensionContext
    }

    private var order: [String] = []
    private var entries: [String: Entry] = [:]
    private var active: [String: Active] = [:]
    private var activating: Set<String> = []
    private var loadErrors: [String: String] = [:]
    private var latestVersions: [String: SemanticVersion] = [:]
    private var watcher: FSEventsWatcher?
    private var pendingChangedPaths = Set<String>()
    private var reloadDebounce: Task<Void, Never>?
    /// `harbor reload` requests (distributed notification), observed in developer mode only.
    private var reloadRequestObserver: NSObjectProtocol?
    private let failurePolicy = ExtensionFailurePolicy.standard
    private lazy var logTap = ExtensionLogTap(diagnostics: diagnostics)

    public init(services: ExtensionServices, logger: HarborLogger, supportDirectory: URL, hostVersion: SemanticVersion,
                stateProvider: @escaping (String) -> ExtensionUserState,
                stateWriter: @escaping (String, ExtensionUserState) -> Void,
                secretStore: SecretStoring = KeychainSecretStore()) {
        self.services = services
        self.secretStore = secretStore
        self.logger = logger
        self.supportDirectory = supportDirectory
        self.hostVersion = hostVersion
        self.stateProvider = stateProvider
        self.stateWriter = stateWriter
        try? fileManager.createDirectory(at: extensionsDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
    }

    // MARK: - Registration & discovery

    /// Registers an extension compiled into Harbor. Opt-in built-ins
    /// (`enabledByDefault: false`, e.g. the Claude plug-in) start disabled and
    /// go through the permission sheet like any third-party extension.
    /// When `enabledByDefault` is nil, `HarborExtensionDefaults.isEnabledByDefault` decides (default true).
    public func register(builtin: HarborExtension, enabledByDefault: Bool? = nil) {
        let m = builtin.manifest
        let defaultOn = enabledByDefault ?? (builtin as? HarborExtensionDefaults)?.isEnabledByDefault ?? true
        if entries[m.id] == nil { order.append(m.id) }
        entries[m.id] = Entry(manifest: m, source: .builtin, builtin: builtin, enabledByDefault: defaultOn, issues: validator.validate(m))
        refreshRecords()
        Task { await self.syncActivation(m.id) }
    }

    /// Scans the Extensions folder, (re)loading new, changed and removed extensions.
    public func discover() async {
        let root = extensionsDirectory
        let scanner = ExtensionScanner(validator: validator)
        let found = await Task.detached(priority: .utility) { scanner.scan(root: root) }.value

        var broken: [DiscoveredExtension] = []
        var seen = Set<String>()
        for d in found {
            guard let m = d.manifest, d.loadError == nil else { broken.append(d); continue }
            if entries[m.id]?.source.isBuiltin == true || seen.contains(m.id) {
                var copy = d
                copy.loadError = ExtensionRegistryError.idConflict(m.id).errorDescription
                broken.append(copy)
                continue
            }
            seen.insert(m.id)
            let changed = entries[m.id]?.manifest != m || entries[m.id]?.source != .folder(d.folder)
            if entries[m.id] == nil { order.append(m.id) }
            entries[m.id] = Entry(manifest: m, source: .folder(d.folder), builtin: nil, enabledByDefault: true, issues: d.issues)
            if changed, active[m.id] != nil { deactivateNow(m.id) }
        }
        // Folders that disappeared.
        for (id, e) in entries where !e.source.isBuiltin && !seen.contains(id) {
            deactivateNow(id)
            entries[id] = nil
            order.removeAll { $0 == id }
        }
        brokenExtensions = broken
        refreshRecords()
        refreshExamples()
        if developerMode { updateWatching() }
        for id in order { await syncActivation(id) }
    }

    // MARK: - User actions

    public func setEnabled(_ id: String, _ enabled: Bool) async {
        guard entries[id] != nil else { return }
        stateWriter(id, ExtensionFailurePolicy.userSetEnabled(enabled, effectiveState(id)))
        loadErrors[id] = nil
        refreshRecords()
        await syncActivation(id)
    }

    public func grant(_ id: String, permissions: [ExtensionPermission]) async {
        guard entries[id] != nil else { return }
        stateWriter(id, ExtensionPolicy.granting(permissions, to: effectiveState(id)))
        // Grants change the services an extension gets: restart it.
        deactivateNow(id)
        refreshRecords()
        await syncActivation(id)
    }

    public func revoke(_ id: String, permissions: [ExtensionPermission]) async {
        guard entries[id] != nil else { return }
        stateWriter(id, ExtensionPolicy.denying(permissions, to: effectiveState(id)))
        deactivateNow(id)
        refreshRecords()
        await syncActivation(id)
    }

    /// Saves extension settings (from the generated form) and tells the running extension.
    /// Fields of type `secret` go to the Keychain; only the other fields are persisted.
    public func updateSettings(_ id: String, _ settings: [String: JSONValue]) {
        guard let entry = entries[id] else { return }
        let split = ExtensionSecrets.split(settings, secretKeys: ExtensionSecrets.secretKeys(entry.manifest))
        var secrets = self.secrets(id)
        for (key, value) in split.store where secrets[key] != value {
            do { try secretStore.setSecret(value, extensionID: id, key: key); secrets[key] = value }
            catch { logger.error("Couldn't save secret setting \(key) of \(id): \(error.localizedDescription)", category: "extensions") }
        }
        for key in split.delete where secrets[key] != nil {
            do { try secretStore.setSecret(nil, extensionID: id, key: key); secrets[key] = nil }
            catch { logger.error("Couldn't delete secret setting \(key) of \(id): \(error.localizedDescription)", category: "extensions") }
        }
        secretCache[id] = secrets
        var s = effectiveState(id)
        s.settings = split.plain
        stateWriter(id, s)
        active[id]?.context.updateSettings(ExtensionSecrets.merged(split.plain, secrets: secrets))
        refreshRecords()
    }

    /// Stored secrets of an extension. The first call also moves secrets that an older
    /// Harbor (or a hand-edited settings file) kept in plain JSON into the Keychain.
    private func secrets(_ id: String) -> [String: String] {
        if let cached = secretCache[id] { return cached }
        guard let entry = entries[id] else { return [:] }
        let keys = ExtensionSecrets.secretKeys(entry.manifest)
        var out: [String: String] = [:]
        guard !keys.isEmpty else { secretCache[id] = out; return out }
        for key in keys { if let v = secretStore.secret(extensionID: id, key: key) { out[key] = v } }
        var state = stateProvider(id)
        let legacy = ExtensionSecrets.split(state.settings.filter { keys.contains($0.key) }, secretKeys: keys)
        if !legacy.store.isEmpty || !legacy.delete.isEmpty {
            var migrated = true
            for (key, value) in legacy.store {
                do { try secretStore.setSecret(value, extensionID: id, key: key); out[key] = value }
                catch { migrated = false; logger.error("Couldn't move secret setting \(key) of \(id) to the Keychain: \(error.localizedDescription)", category: "extensions") }
            }
            if migrated {
                for key in keys { state.settings[key] = nil }
                stateWriter(id, state)
            }
        }
        secretCache[id] = out
        return out
    }

    /// Copies an extension folder into the Extensions directory (replacing an
    /// older copy with the same id) and loads it. It stays inactive until its
    /// permissions are granted.
    @discardableResult
    public func install(from folderURL: URL) throws -> ExtensionManifest {
        let inspected = ExtensionScanner(validator: validator).inspect(folder: folderURL)
        if let err = inspected.loadError { throw ExtensionRegistryError.invalidExtension(err) }
        guard let manifest = inspected.manifest else { throw ExtensionRegistryError.invalidExtension("manifest.json is missing") }
        if let firstError = inspected.issues.first(where: { $0.severity == .error }) {
            throw ExtensionRegistryError.invalidExtension(firstError.description)
        }
        if entries[manifest.id]?.source.isBuiltin == true { throw ExtensionRegistryError.idConflict(manifest.id) }

        let destination = extensionsDirectory.appendingPathComponent(ExtensionPaths.safeFolderName(for: manifest.id), isDirectory: true)
        guard ExtensionPaths.isDirectChild(destination, of: extensionsDirectory) else {
            throw ExtensionRegistryError.invalidExtension("can't install \(manifest.id) outside the Extensions folder")
        }
        if folderURL.standardizedFileURL != destination.standardizedFileURL {
            deactivateNow(manifest.id)
            // Shared with `harbor install`: copies links as links, then re-checks the copy for
            // links that leave the folder (in case the source changed after validation).
            do {
                try ExtensionFolderInstaller.copy(folderURL, to: destination, extensionsDirectory: extensionsDirectory, fileManager: fileManager)
            } catch let failure as ExtensionFolderInstaller.Failure {
                throw ExtensionRegistryError.invalidExtension(failure.errorDescription ?? "\(failure)")
            }
        }
        logger.info("Installed extension \(manifest.id) \(manifest.version)", category: "extensions")
        Task { await self.discover() }
        return manifest
    }

    /// Moves a folder extension to the Trash and forgets its state (its data folder is kept).
    public func uninstall(_ id: String) throws {
        guard let e = entries[id] else { throw ExtensionRegistryError.notFound(id) }
        guard let folder = e.source.folderURL else { throw ExtensionRegistryError.cannotUninstallBuiltin }
        // Only ever delete a direct child of the Extensions folder (a symlinked
        // extension folder loses its link, never the target).
        guard ExtensionPaths.isDirectChild(folder, of: extensionsDirectory) else {
            throw ExtensionRegistryError.invalidExtension("\(folder.path) is not in the Extensions folder")
        }
        deactivateNow(id)
        do { try fileManager.trashItem(at: folder, resultingItemURL: nil) }
        catch { try fileManager.removeItem(at: folder) }
        entries[id] = nil
        order.removeAll { $0 == id }
        stateWriter(id, ExtensionUserState())
        for key in Array((secretCache[id] ?? [:]).keys) { try? secretStore.setSecret(nil, extensionID: id, key: key) }
        secretCache[id] = nil
        refreshRecords()
    }

    /// Lets a native extension that was downloaded from the internet load: removes the
    /// quarantine attribute from its folder. Call only after the user confirmed, in a
    /// dialog that says native extensions run with full access to their Mac.
    public func allowDownloadedBundle(_ id: String) async throws {
        guard let e = entries[id], let folder = e.source.folderURL else { throw ExtensionRegistryError.notFound(id) }
        try BundleTrust.removeQuarantine(in: folder)
        logger.info("User allowed downloaded native bundle \(id)", category: "extensions")
        await reload(id)
    }

    /// True if a native extension is blocked only because it is quarantined.
    public func needsDownloadApproval(_ id: String) -> Bool {
        guard let e = entries[id], e.manifest.runtime == .native, let folder = e.source.folderURL,
              let url = ExtensionPaths.entryURL(folder: folder, entry: e.manifest.entry) else { return false }
        return BundleTrust.isQuarantined(url)
    }

    /// Stops and restarts an extension, re-reading its folder.
    public func reload(_ id: String) async {
        guard let e = entries[id] else { return }
        let started = Date()
        defer { if developerMode { reportReload(id, started: started) } }
        deactivateNow(id)
        loadErrors[id] = nil
        if let folder = e.source.folderURL {
            let d = ExtensionScanner(validator: validator).inspect(folder: folder)
            if let m = d.manifest, m.id == id {
                entries[id]?.manifest = m
                entries[id]?.issues = d.issues
            } else {
                loadErrors[id] = d.loadError ?? "The manifest id changed; use Rescan."
            }
        }
        reloadGeneration[id, default: 0] += 1
        refreshRecords()
        await syncActivation(id)
    }

    /// Lets an update checker report the newest version available.
    public func setLatestVersion(_ version: SemanticVersion?, for id: String) {
        latestVersions[id] = version
        refreshRecords()
    }

    public func record(_ id: String) -> ExtensionRecord? { records.first { $0.id == id } }

    /// Reveals an extension's folder (or the Extensions folder) in Finder.
    public func revealInFinder(_ id: String? = nil) {
        let url = id.flatMap { entries[$0]?.source.folderURL } ?? extensionsDirectory
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Installs a bundled example.
    public func installExample(_ example: DiscoveredExtension) throws {
        try install(from: example.folder)
    }

    // MARK: - Catalog & views

    /// Widgets of runnable extensions, built-ins first.
    public var widgetCatalog: [WidgetCatalogEntry] {
        records.filter { $0.status.isRunnable }
            .sorted { ($0.source.isBuiltin ? 0 : 1, $0.manifest.name) < ($1.source.isBuiltin ? 0 : 1, $1.manifest.name) }
            .flatMap { r in r.manifest.widgets.map { WidgetCatalogEntry(extensionID: r.id, extensionName: r.manifest.name, contribution: $0, isBuiltin: r.source.isBuiltin) } }
    }

    /// The host view for a widget dock item (background, phases, errors included).
    public func widgetView(for item: DockItem, render: WidgetRenderInfo) -> AnyView {
        guard case .widget(let instance) = item.content else { return AnyView(EmptyView()) }
        return AnyView(WidgetHostView(registry: self, itemID: item.id, instance: instance, render: render))
    }

    /// An icon-sized dock item contributed by an extension, if it is active.
    public func dockItemView(for item: DockItem, extensionID: String, kind: String) -> AnyView? {
        guard let a = active[extensionID] else { return nil }
        return a.instance.makeDockItemView(kind: kind, context: DockItemContext(itemID: item.id, extensionContext: a.context))
    }

    /// The panel an extension dock item or widget opens on click, if it has one.
    public func dockItemPanel(for item: DockItem) -> AnyView? {
        guard let t = interactionTarget(item) else { return nil }
        return t.active.instance.makeDockItemPanel(kind: t.kind, context: DockItemContext(itemID: item.id, extensionContext: t.active.context))
    }

    /// A widget's name from its extension's manifest ("Now Playing", "Agent Sessions").
    public func displayName(for item: DockItem) -> String {
        if case .widget(let w) = item.content, let entry = entries[w.extensionID],
           let name = entry.manifest.widgets.first(where: { $0.kind == w.kind })?.name { return name }
        return item.displayName
    }

    /// The view a widget's extension draws on the dock's edge above its tile, if any.
    public func tileTopper(for item: DockItem) -> AnyView? {
        guard let t = interactionTarget(item), t.widget != nil else { return nil }
        return t.active.instance.makeTileTopper(kind: t.kind, context: DockItemContext(itemID: item.id, extensionContext: t.active.context))
    }

    /// The hover card an extension dock item or widget shows, if it has one.
    public func hoverCard(for item: DockItem) -> AnyView? {
        guard let t = interactionTarget(item) else { return nil }
        return t.active.instance.makeHoverCard(kind: t.kind, context: DockItemContext(itemID: item.id, extensionContext: t.active.context))
    }

    public func performDockItemAction(for item: DockItem, extensionID: String, kind: String) {
        guard let a = active[extensionID] else { return }
        // `handleTap`'s default calls `performDockItemAction` for dock items.
        a.instance.handleTap(kind: kind, context: InteractionContext(itemID: item.id, widget: nil, extensionContext: a.context))
    }

    // MARK: Taps and drops (HarborExtension.handleTap / handleDrop)

    /// The extension, kind and widget instance behind a dock item, if an extension provides it.
    private func interactionTarget(_ item: DockItem) -> (active: Active, entry: Entry, kind: String, widget: WidgetInstance?)? {
        let id: String, kind: String, widget: WidgetInstance?
        switch item.content {
        case .widget(let w): id = w.extensionID; kind = w.kind; widget = w
        case .extensionItem(let ref): id = ref.extensionID; kind = ref.kind; widget = nil
        default: return nil
        }
        guard let a = active[id], let entry = entries[id] else { return nil }
        return (a, entry, kind, widget)
    }

    /// A widget or extension dock item was activated (click on the tile, Return, VoiceOver).
    public func handleTap(for item: DockItem) {
        guard let t = interactionTarget(item) else { return }
        t.active.instance.handleTap(kind: t.kind, context: InteractionContext(itemID: item.id, widget: t.widget, extensionContext: t.active.context))
    }

    /// Whether the dock should offer file drops on this item: the extension is running and its
    /// manifest declares `"actions": {"onDrop": …}` (or a built-in overrides `acceptsDrop`).
    public func acceptsDrop(for item: DockItem) -> Bool {
        guard let t = interactionTarget(item) else { return false }
        return t.entry.manifest.acceptsDrops || t.active.instance.acceptsDrop(kind: t.kind)
    }

    /// Files dropped on a widget or extension dock item. False if nothing took them.
    @discardableResult
    public func handleDrop(urls: [URL], for item: DockItem) -> Bool {
        guard !urls.isEmpty, acceptsDrop(for: item), let t = interactionTarget(item) else { return false }
        return t.active.instance.handleDrop(urls: urls, kind: t.kind,
                                            context: InteractionContext(itemID: item.id, widget: t.widget, extensionContext: t.active.context))
    }

    /// The custom settings view an extension provides, if any.
    public func settingsView(for id: String) -> AnyView? {
        guard let a = active[id] else { return nil }
        return a.instance.makeSettingsView(context: a.context)
    }

    /// What a widget host should show for an instance. Internal to the host views.
    enum WidgetResolution {
        case view(AnyView)
        case unavailable(title: String, message: String, symbol: String, canRetry: Bool)
    }

    func resolveWidget(instanceID: UUID, instance: WidgetInstance) -> WidgetResolution {
        guard let entry = entries[instance.extensionID] else {
            return .unavailable(title: "Missing extension", message: "\(instance.extensionID) isn't installed.", symbol: "puzzlepiece.extension", canRetry: false)
        }
        guard let a = active[instance.extensionID] else {
            let status = records.first { $0.id == instance.extensionID }?.status ?? .disabled
            switch status {
            case .disabled:
                let paused = isPausedBySafeMode(instance.extensionID)
                return .unavailable(title: entry.manifest.name, message: paused ? "Paused (Safe Mode)" : "Extension is off",
                                    symbol: paused ? "pause.circle" : "power", canRetry: false)
            case .needsPermission:
                return .unavailable(title: entry.manifest.name, message: "Needs permission", symbol: "hand.raised", canRetry: false)
            case .incompatible(let why), .error(let why):
                return .unavailable(title: entry.manifest.name, message: why, symbol: "exclamationmark.triangle", canRetry: true)
            case .enabled, .updateAvailable:
                if let err = loadErrors[instance.extensionID] {
                    return .unavailable(title: entry.manifest.name, message: err, symbol: "exclamationmark.triangle", canRetry: true)
                }
                return .unavailable(title: entry.manifest.name, message: "Starting…", symbol: "hourglass", canRetry: false)
            }
        }
        guard entry.manifest.widget(kind: instance.kind) != nil || entry.source.isBuiltin else {
            return .unavailable(title: entry.manifest.name, message: "Unknown widget \"\(instance.kind)\"", symbol: "questionmark.square.dashed", canRetry: false)
        }
        let ctx = WidgetContext(instanceID: instanceID, instance: instance, extensionContext: a.context)
        guard let view = a.instance.makeWidgetView(kind: instance.kind, context: ctx) else {
            return .unavailable(title: entry.manifest.name, message: "Unknown widget \"\(instance.kind)\"", symbol: "questionmark.square.dashed", canRetry: false)
        }
        return .view(view)
    }

    // MARK: - ExtensionHost

    public func reloadWidgets(extensionID: String) {
        reloadGeneration[extensionID, default: 0] += 1
    }

    public func setProgress(_ progress: Double?, forAppBundleID bundleID: String, extensionID: String) {
        track(\.progress, bundleID, set: progress != nil, extensionID: extensionID)
        hostDelegate?.extensionSetProgress(progress, bundleID: bundleID)
    }

    public func setBadge(_ badge: String?, forAppBundleID bundleID: String, extensionID: String) {
        track(\.badges, bundleID, set: badge != nil, extensionID: extensionID)
        hostDelegate?.extensionSetBadge(badge, bundleID: bundleID)
    }

    public func setStatus(_ status: AppStatus?, forAppBundleID bundleID: String, extensionID: String) {
        track(\.statuses, bundleID, set: status != nil, extensionID: extensionID)
        hostDelegate?.extensionSetStatus(status, bundleID: bundleID)
    }

    public func setTransientWidget(kind: String?, size: WidgetSize, extensionID: String) {
        guard let kind else {
            if transientWidgets.removeValue(forKey: extensionID) != nil { hostDelegate?.extensionSetTransientWidget(nil, extensionID: extensionID) }
            return
        }
        // Only a widget the extension declares, and only while it is running (or starting:
        // `activate` may already have something to show).
        guard active[extensionID] != nil || activating.contains(extensionID), let manifest = entries[extensionID]?.manifest,
              let contribution = manifest.widget(kind: kind) else {
            logger.warning("Ignored transient widget \(kind) from \(extensionID): not a running extension's widget", category: "extensions")
            return
        }
        let instance = WidgetInstance(extensionID: extensionID, kind: kind, size: contribution.nearestSupportedSize(to: size))
        let item = DockItem(id: UUID.deterministic(from: "transient-widget:" + extensionID), content: .widget(instance), isPinned: false)
        guard transientWidgets[extensionID] != item else { return }
        transientWidgets[extensionID] = item
        hostDelegate?.extensionSetTransientWidget(item, extensionID: extensionID)
    }

    /// The widget each extension is showing for a while (`setTransientWidget`).
    private var transientWidgets: [String: DockItem] = [:]

    /// App decorations (badge, progress, status) each extension has set, so they
    /// can be cleared when the extension stops.
    private struct Decorations { var badges = Set<String>(); var progress = Set<String>(); var statuses = Set<String>() }
    private var decorations: [String: Decorations] = [:]

    private func track(_ key: WritableKeyPath<Decorations, Set<String>>, _ bundleID: String, set: Bool, extensionID: String) {
        var d = decorations[extensionID] ?? Decorations()
        if set { d[keyPath: key].insert(bundleID) } else { d[keyPath: key].remove(bundleID) }
        decorations[extensionID] = d
    }

    private func clearDecorations(of extensionID: String) {
        guard let d = decorations.removeValue(forKey: extensionID) else { return }
        for b in d.badges { hostDelegate?.extensionSetBadge(nil, bundleID: b) }
        for b in d.progress { hostDelegate?.extensionSetProgress(nil, bundleID: b) }
        for b in d.statuses { hostDelegate?.extensionSetStatus(nil, bundleID: b) }
    }

    private func clearTransientWidget(of extensionID: String) {
        if transientWidgets.removeValue(forKey: extensionID) != nil { hostDelegate?.extensionSetTransientWidget(nil, extensionID: extensionID) }
    }

    public func postNotification(title: String, body: String, extensionID: String) {
        // Only trusted built-ins, or extensions that declared notifications and were granted them.
        guard let entry = entries[extensionID],
              (entry.source.isBuiltin && entry.enabledByDefault)
                || (entry.manifest.permissions.contains(.notifications)
                    && effectiveState(extensionID).grantedPermissions.contains(ExtensionPermission.notifications.key)) else {
            logger.warning("\(extensionID) tried to post a notification without the notifications permission", category: "extensions")
            return
        }
        // UNUserNotificationCenter requires a real app bundle (not `swift run`).
        guard Bundle.main.bundleIdentifier != nil else { return }
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.subtitle = entries[extensionID]?.manifest.name ?? ""
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        // Ask macOS each time (cheap): a permission granted later in System Settings
        // works at once, without restarting Harbor.
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in if granted { center.add(request) } }
            case .authorized, .provisional, .ephemeral:
                center.add(request)
            default:
                break
            }
        }
    }

    public func openURL(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else {
            logger.warning("Blocked opening non-web URL \(url.absoluteString)", category: "extensions")
            return
        }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Activation

    private func effectiveState(_ id: String) -> ExtensionUserState {
        guard let e = entries[id] else { return stateProvider(id) }
        return ExtensionPolicy.effectiveState(manifest: e.manifest, state: stateProvider(id), isBuiltin: e.source.isBuiltin, enabledByDefault: e.enabledByDefault)
    }

    private func status(_ id: String) -> ExtensionStatus {
        guard let e = entries[id] else { return .error("Not found") }
        if isPausedBySafeMode(id) { return .disabled }
        return resolver.status(for: e.manifest, state: effectiveState(id), latestVersion: latestVersions[id], loadError: loadErrors[id])
    }

    /// Activates or deactivates an extension so it matches its status.
    private func syncActivation(_ id: String) async {
        guard let entry = entries[id] else { return }
        let runnable = status(id).isRunnable
        if !runnable {
            if active[id] != nil { deactivateNow(id); refreshRecords() }
            return
        }
        guard active[id] == nil, !activating.contains(id) else { return }
        activating.insert(id)
        defer { activating.remove(id) }
        do {
            let instance = try makeInstance(entry)
            (instance as? MonitoredExtension)?.monitor = makeMonitor(id)
            let context = makeContext(entry)
            try await instance.activate(context: context)
            // The user may have disabled it while it was starting.
            guard status(id).isRunnable, entries[id] != nil else { instance.deactivate(); return }
            active[id] = Active(instance: instance, context: context)
            loadErrors[id] = nil
            logger.info("Activated \(id)", category: "extensions")
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
            loadErrors[id] = message
            logger.error("Failed to activate \(id): \(error)", category: "extensions")
            diagnostics.append(id, level: .error, source: .logger, message: "Couldn't start: \(message)")
            recordFailure(id, kind: .activation, message: message)
            clearTransientWidget(of: id)
        }
        reloadGeneration[id, default: 0] += 1
        refreshRecords()
    }

    private func deactivateNow(_ id: String) {
        guard let a = active.removeValue(forKey: id) else { return }
        a.instance.deactivate()
        clearDecorations(of: id)
        clearTransientWidget(of: id)
        reloadGeneration[id, default: 0] += 1
        logger.info("Deactivated \(id)", category: "extensions")
    }

    /// Stops every extension (call on quit).
    public func deactivateAll() {
        for id in Array(active.keys) { deactivateNow(id) }
        watcher?.stop()
        watcher = nil
    }

    private func makeInstance(_ entry: Entry) throws -> HarborExtension {
        if let b = entry.builtin { return b }
        guard let folder = entry.source.folderURL else { throw ExtensionRegistryError.notFound(entry.manifest.id) }
        let m = entry.manifest
        switch m.runtime {
        case .native:
            guard let url = ExtensionPaths.entryURL(folder: folder, entry: m.entry) else {
                throw ExtensionRegistryError.invalidExtension("entry must point to a .bundle inside the folder")
            }
            let ext = try NativeBundleLoader.load(bundleURL: url, hostSDK: HarborSDKInfo.version)
            guard ext.manifest.id == m.id else {
                throw ExtensionRegistryError.loadFailed("Bundle reports id \(ext.manifest.id) but manifest.json says \(m.id)")
            }
            return ext
        case .script:
            return try ScriptExtension(manifest: m, folder: folder, hostVersion: hostVersion)
        case .web:
            return try WebExtension(manifest: m, folder: folder)
        case .builtin:
            throw ExtensionRegistryError.invalidExtension("runtime \"builtin\" is reserved for extensions compiled into Harbor")
        }
    }

    private func makeContext(_ entry: Entry) -> ExtensionContext {
        let id = entry.manifest.id
        let state = effectiveState(id)
        let grants = ExtensionPolicy.grants(manifest: entry.manifest, granted: state.grantedPermissions, trustedBuiltin: entry.source.isBuiltin && entry.enabledByDefault)
        let gated = ExtensionServices(
            nowPlaying: grants.nowPlaying ? services.nowPlaying : nil,
            systemStats: grants.systemStats ? services.systemStats : nil,
            weather: grants.weather ? services.weather : nil,
            calendar: grants.calendar ? services.calendar : nil,
            runningApps: grants.runningApps ? services.runningApps : nil,
            appControl: grants.appControl ? services.appControl : nil)
        let support = dataDirectory.appendingPathComponent(ExtensionPaths.safeFolderName(for: id), isDirectory: true)
        try? fileManager.createDirectory(at: support, withIntermediateDirectories: true)
        let storage = FileKeyValueStore(fileURL: support.appendingPathComponent("storage.json"))
        return ExtensionContext(manifest: entry.manifest, logger: ScopedLogger(base: logger, extensionID: id, tap: logTap), storage: storage, services: gated,
                                supportDirectory: support, bundleDirectory: entry.source.folderURL,
                                settings: ExtensionSecrets.merged(state.settings, secrets: secrets(id)),
                                // Only permissions this manifest declares count (a grant left over
                                // from an older version doesn't).
                                grantedPermissions: ExtensionPolicy.declaredGrants(manifest: entry.manifest, granted: state.grantedPermissions),
                                host: self)
    }

    // MARK: - Health: failures, Safe Mode, reload toasts

    /// Counts a failure (activation error, script timeout/crash, web content
    /// process crash). Three within five minutes turn a folder extension off
    /// ("Stopped responding 3×"). In developer mode failures are only logged,
    /// so iterating on a broken extension doesn't get it switched off.
    func recordFailure(_ id: String, kind: ExtensionFailureKind, message: String) {
        guard let e = entries[id], ExtensionFailurePolicy.tracks(isBuiltin: e.source.isBuiltin) else { return }
        logger.warning("\(id): \(kind.title): \(message)", category: "extensions")
        guard !developerMode else { return }
        let outcome = failurePolicy.recording(failureAt: Date(), in: effectiveState(id))
        stateWriter(id, outcome.state)
        if outcome.didStop {
            logger.error("\(id) stopped responding \(outcome.count) times; turned it off", category: "extensions")
            diagnostics.append(id, level: .error, source: .logger, message: failurePolicy.stoppedNote)
            deactivateNow(id)
            diagnostics.show(ExtensionToast(extensionID: id, extensionName: e.manifest.name, outcome: .stopped(failurePolicy.stoppedStatus)))
        }
        refreshRecords()
    }

    /// Turns an extension Harbor stopped back on, forgetting its failures.
    public func reenable(_ id: String) async {
        guard entries[id] != nil else { return }
        stateWriter(id, ExtensionFailurePolicy.reenabled(effectiveState(id)))
        loadErrors[id] = nil
        refreshRecords()
        await syncActivation(id)
    }

    /// Starts a Safe Mode session: folder extensions stop and stay paused until
    /// `exitSafeMode()`. Nothing is persisted. Call before `discover()`.
    public func enterSafeMode(_ reason: SafeModeReason) {
        safeModeReason = reason
        logger.warning("Safe Mode (\(reason)): extensions from the Extensions folder are paused", category: "extensions")
        for id in Array(active.keys) where isPausedBySafeMode(id) { deactivateNow(id) }
        refreshRecords()
    }

    /// Leaves Safe Mode and starts every enabled extension.
    public func exitSafeMode() async {
        guard safeModeReason != nil else { return }
        safeModeReason = nil
        safeModeEnded?()
        refreshRecords()
        for id in order { await syncActivation(id) }
    }

    private func isPausedBySafeMode(_ id: String) -> Bool {
        guard safeModeReason != nil, let e = entries[id] else { return false }
        return SafeModePolicy.pauses(isBuiltin: e.source.isBuiltin)
    }

    private func makeMonitor(_ id: String) -> ExtensionMonitor {
        ExtensionMonitor(extensionID: id, diagnostics: diagnostics) { [weak self] kind, message in
            self?.recordFailure(id, kind: kind, message: message)
        }
    }

    /// Developer-mode HUD after a reload: "Reloaded X in 0.9 s" or the error.
    private func reportReload(_ id: String, started: Date) {
        guard let e = entries[id], !isPausedBySafeMode(id) else { return }
        let outcome: ExtensionToast.Outcome
        switch status(id) {
        case .enabled, .updateAvailable:
            if let err = loadErrors[id] { outcome = .failed(err) } else { outcome = .reloaded(duration: Date().timeIntervalSince(started)) }
        case .error(let why), .incompatible(let why):
            outcome = .failed(why)
        case .disabled, .needsPermission:
            return
        }
        let toast = ExtensionToast(extensionID: id, extensionName: e.manifest.name, outcome: outcome)
        diagnostics.append(id, level: toast.isError ? .error : .info, source: .logger,
                           message: [toast.title, toast.detail].compactMap { $0 }.joined(separator: ": "))
        diagnostics.show(toast)
    }

    // MARK: - Records

    private func refreshRecords() {
        records = order.compactMap { id in
            guard let e = entries[id] else { return nil }
            let state = effectiveState(id)
            var shown = state
            shown.settings = ExtensionSecrets.merged(state.settings, secrets: secrets(id))
            var record = ExtensionRecord(manifest: e.manifest, status: status(id), source: e.source, lastError: loadErrors[id],
                                         issues: e.issues.filter { $0.severity == .warning }, isActive: active[id] != nil,
                                         missingPermissions: resolver.missingPermissions(e.manifest, state: state), userState: shown)
            record.isTrustedBuiltin = e.source.isBuiltin && e.enabledByDefault
            record.isPausedBySafeMode = isPausedBySafeMode(id)
            return record
        }
    }

    private func refreshExamples() {
        guard let dir = examplesDirectory else { examples = []; return }
        let scanner = ExtensionScanner(validator: validator)
        examples = scanner.scan(root: dir).filter { $0.manifest != nil }
        // An installed copy of a bundled example that is older shows under Updates.
        var changed = false
        for example in examples {
            guard let m = example.manifest, let entry = entries[m.id], case .folder = entry.source else { continue }
            let newer: SemanticVersion? = m.version > entry.manifest.version ? m.version : nil
            if latestVersions[m.id] != newer { latestVersions[m.id] = newer; changed = true }
        }
        if changed { refreshRecords() }
    }

    // MARK: - Developer mode

    private func updateWatching() {
        watcher?.stop()
        watcher = nil
        if let observer = reloadRequestObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
            reloadRequestObserver = nil
        }
        guard developerMode else { return }
        // `harbor reload <id>` (HarborCLI) posts this; only honoured in developer mode, and only
        // reloads (any process of the user can post a distributed notification).
        reloadRequestObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(ExtensionReloadRequest.notificationName), object: nil, queue: .main
        ) { [weak self] note in
            guard let request = ExtensionReloadRequest(object: note.object as? String) else { return }
            MainActor.assumeIsolated { self?.handleReloadRequest(request) }
        }
        let w = FSEventsWatcher(paths: [extensionsDirectory.path], latency: 0.3) { [weak self] paths in
            Task { @MainActor in self?.filesChanged(paths) }
        }
        w.start()
        watcher = w
        logger.info("Developer mode: watching \(extensionsDirectory.path)", category: "extensions")
    }

    private func handleReloadRequest(_ request: ExtensionReloadRequest) {
        Task { [weak self] in
            guard let self else { return }
            switch request {
            case .all:
                await self.discover()
                for (id, e) in self.entries where !e.source.isBuiltin { await self.reload(id) }
            case .extensionID(let id):
                // A folder `harbor install` just copied isn't known yet: rescan first.
                if self.entries[id] == nil { await self.discover() }
                if self.entries[id] != nil {
                    await self.reload(id)
                } else {
                    self.logger.warning("harbor reload: no extension with id \(id)", category: "extensions")
                }
            }
        }
    }

    private func filesChanged(_ paths: [String]) {
        pendingChangedPaths.formUnion(paths)
        reloadDebounce?.cancel()
        reloadDebounce = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, let self else { return }
            let changed = self.pendingChangedPaths
            self.pendingChangedPaths.removeAll()
            await self.applyFileChanges(changed)
        }
    }

    private func applyFileChanges(_ paths: Set<String>) async {
        let root = extensionsDirectory.standardizedFileURL.resolvingSymlinksInPath().path
        var affected = Set<String>()
        var structural = false
        for p in paths {
            let resolved = URL(fileURLWithPath: p).standardizedFileURL.resolvingSymlinksInPath().path
            guard resolved == root || resolved.hasPrefix(root.hasSuffix("/") ? root : root + "/") else { continue }
            let rel = resolved.dropFirst(root.count).split(separator: "/")
            if rel.count <= 1 || rel.last == "manifest.json" { structural = true }
            if let first = rel.first {
                for (id, e) in entries where e.source.folderURL?.lastPathComponent == String(first) { affected.insert(id) }
            }
        }
        if structural { await discover() }
        for id in affected {
            if entries[id]?.manifest.runtime == .native {
                logger.warning("\(id): native bundles can't be unloaded; restart Harbor to pick up a rebuilt bundle", category: "extensions")
            }
            await reload(id)
        }
    }
}

/// Prefixes log lines with the extension id.
struct ScopedLogger: HarborLogger {
    let base: HarborLogger
    let extensionID: String
    /// Also copies each line into the developer log panel.
    var tap: ExtensionLogTap? = nil
    func log(_ level: LogLevel, _ message: @autoclosure () -> String, category: String) {
        let text = message()
        base.log(level, text, category: "ext:" + extensionID)
        tap?.record(extensionID, level: level, message: category == "harbor" ? text : "[\(category)] \(text)")
    }
}
