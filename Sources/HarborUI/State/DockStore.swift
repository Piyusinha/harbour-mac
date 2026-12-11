import Foundation
import SwiftUI
import HarborCore

/// The single source of truth for the dock UI.
///
/// Owns `HarborSettings`, routes every layout mutation through `DockEditor`
/// (invariants + undo), mirrors live system state (running apps, badges, Trash)
/// into `@Published` properties, and persists changes with a short debounce.
@MainActor
public final class DockStore: ObservableObject {
    @Published public private(set) var settings: HarborSettings {
        didSet { refreshUndoState() }
    }
    @Published public var isEditing = false
    @Published public private(set) var runningApps: [RunningAppInfo] = []
    @Published public private(set) var badges: [String: String] = [:]
    @Published public private(set) var attention: Set<String> = []
    /// Live progress per app bundle id, set by extensions (e.g. downloads, builds).
    @Published public private(set) var progress: [String: Double] = [:]
    /// Live status pills per app bundle id, set by extensions.
    @Published public private(set) var statuses: [String: AppStatus] = [:]
    /// Widgets extensions show for a while (Dictation while it listens), by extension id.
    /// Live state: drawn at the front of the widget group, never saved.
    @Published public private(set) var transientWidgets: [String: DockItem] = [:]
    /// Minimised windows shown as cards before Trash (only while
    /// `behaviour.minimizeIntoIcon` is off; otherwise always empty).
    @Published public private(set) var minimizedWindows: [MinimizedWindowReference] = []
    /// Global shortcuts that couldn't be registered, with the reason (shown in Settings).
    @Published public private(set) var hotKeyProblems: [HarborHotKeyAction: String] = [:]
    @Published public private(set) var trashFull = false
    @Published public private(set) var displays: [DisplayInfo] = []
    @Published public private(set) var lastError: String?
    /// Whether macOS is in Dark Mode. Set by the app shell (HarborApp observes
    /// `NSApp.effectiveAppearance`); drives `followSystemAppearance`.
    @Published public private(set) var systemIsDark = false
    /// Wallpaper-matched tint per physical display id (`DisplayInfo.id`), set by
    /// the app shell's `WallpaperTintObserver`; drives `matchWallpaperTint`.
    @Published public private(set) var wallpaperTints: [String: RGBAColor] = [:]
    /// How often each app is used; decides which running apps get an icon and
    /// which go into the overflow stack. Saved next to settings.json.
    @Published public private(set) var usage = AppUsageStats()
    /// The smart dock's ranked suggestions (installed apps' history + `usage`).
    @Published public private(set) var suggestions: [AppSuggestion] = []
    private var appHistory: [AppHistoryRecord] = []
    /// Always shown after Finder by the smart dock, when installed: the Apps launcher.
    public private(set) lazy var essentials: [AppReference] = {
        let candidates = [AppReference(bundleIdentifier: "com.apple.apps.launcher", displayName: "Apps"),
                          AppReference(bundleIdentifier: "com.apple.launchpad.launcher", displayName: "Launchpad")]
        return candidates.filter { services.appControl.path(for: $0) != nil }.prefix(1).map { $0 }
    }()
    private var lastActiveKey: String?
    private var usageSaveTask: Task<Void, Never>?
    private let usageURL = JSONFileSettingsStore.defaultDirectory().appendingPathComponent("usage.json")

    public let services: DockServices
    private let store: SettingsStoring
    private let layoutEngine = DockLayoutEngine()
    private var editors: [UUID: DockEditor] = [:]
    private var subscriptions = Set<HarborSubscription>()
    private var saveTask: Task<Void, Never>?
    /// Badges set by extensions override system badges.
    private var extensionBadges: [String: String] = [:]
    private var systemBadges: [String: String] = [:]
    private let minimizedMonitor: MinimizedWindowsMonitor

    public init(store: SettingsStoring, services: DockServices) {
        self.store = store
        self.services = services
        minimizedMonitor = MinimizedWindowsMonitor(provider: services.windows)
        do {
            settings = try store.load()
        } catch {
            services.logger.error("Failed to load settings: \(error). Using defaults.", category: "store")
            settings = HarborSettings.makeDefault()
            lastError = "Your settings could not be read, so Harbor started with defaults."
        }
        services.windows.capturesWindowImages = settings.behaviour.captureWindowImages
        loadUsage()
        bindServices()
        refreshSuggestions()
        syncMinimizedWindowsMonitor()
    }

    // MARK: - App usage

    private func refreshSuggestions() {
        let ranked = AppSuggestionRanker.rank(history: appHistory, usage: usage, hidden: [])
        // Only the top of the list matters; avoid republishing when it didn't change.
        let top = Array(ranked.prefix(40))
        if top.map(\.app) != suggestions.map(\.app) || top.map(\.habit) != suggestions.map(\.habit) { suggestions = top }
    }

    private func loadUsage() {
        guard let data = try? Data(contentsOf: usageURL),
              let stats = try? JSONFileSettingsStore.makeDecoder().decode(AppUsageStats.self, from: data) else { return }
        usage = stats
    }

    /// Counts an activation whenever a different app comes to the front.
    private func trackActivation(_ apps: [RunningAppInfo]) {
        guard let active = apps.first(where: \.isActive), let key = AppUsageStats.key(for: active) else { return }
        guard key != lastActiveKey else { return }
        lastActiveKey = key
        usage.recordActivation(of: key)
        refreshSuggestions()
        usageSaveTask?.cancel()
        let url = usageURL, stats = usage
        usageSaveTask = Task.detached(priority: .utility) {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, let data = try? JSONFileSettingsStore.makeEncoder().encode(stats) else { return }
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    private func bindServices() {
        services.runningApps.subscribe { [weak self] apps in
            Task { @MainActor in
                guard let self else { return }
                self.trackActivation(apps)
                self.runningApps = apps
                self.minimizedMonitor.setApps(apps)
                if self.minimizedMonitor.isRunning { self.minimizedMonitor.refreshSoon() }
            }
        }.store(in: &subscriptions)
        minimizedMonitor.subscribe { [weak self] windows in
            Task { @MainActor in
                guard let self else { return }
                let shown = MinimizedWindowShelf.isEnabled(self.behaviour) ? windows : []
                if self.minimizedWindows != shown { self.minimizedWindows = shown }
            }
        }.store(in: &subscriptions)
        services.badges.subscribe { [weak self] badges, attention in
            Task { @MainActor in
                guard let self else { return }
                self.systemBadges = badges
                self.badges = badges.merging(self.extensionBadges) { _, ext in ext }
                self.attention = attention
            }
        }.store(in: &subscriptions)
        services.appHistory?.subscribe { [weak self] records in
            Task { @MainActor in
                guard let self else { return }
                self.appHistory = records
                self.refreshSuggestions()
            }
        }.store(in: &subscriptions)
        services.trash.subscribe { [weak self] full in
            Task { @MainActor in self?.trashFull = full }
        }.store(in: &subscriptions)
        services.displays.subscribe { [weak self] displays in
            Task { @MainActor in self?.displays = displays }
        }.store(in: &subscriptions)
    }

    // MARK: - Derived state

    public var activeSpace: DockSpace { settings.activeSpace }
    public var behaviour: DockBehaviour { settings.behaviour }

    public func space(forDisplay displayID: String?) -> DockSpace { settings.space(forDisplay: displayID) }
    public func appearance(forDisplay displayID: String?) -> DockAppearance { settings.appearance(for: space(forDisplay: displayID)) }
    public var appearance: DockAppearance { settings.appearance(for: activeSpace) }

    /// The appearance to draw on a display: like `appearance(forDisplay:)`, with
    /// Light/Dark resolved against the system when `followSystemAppearance` is on.
    /// Settings panes edit `appearance`; only rendering uses this.
    public func effectiveAppearance(forDisplay displayID: String?) -> DockAppearance {
        effectiveAppearance(forDisplay: displayID, screen: displayID)
    }
    /// `effectiveAppearance` for the active Space (previews, toolbars), tinted
    /// from the main display's wallpaper when that is on.
    public var effectiveAppearance: DockAppearance {
        appearance.resolved(systemIsDark: systemIsDark).applyingWallpaperTint(wallpaperTint(forScreen: nil))
    }

    /// The appearance to draw for a Space display id (nil = active Space) on a
    /// physical screen (`DisplayInfo.id`, used for the wallpaper tint; nil = main).
    public func effectiveAppearance(forDisplay displayID: String?, screen screenID: String?) -> DockAppearance {
        appearance(forDisplay: displayID).resolved(systemIsDark: systemIsDark)
            .applyingWallpaperTint(wallpaperTint(forScreen: screenID))
    }

    /// The sampled wallpaper colour for a screen (nil id = main display).
    public func wallpaperTint(forScreen screenID: String?) -> RGBAColor? {
        if let screenID, let c = wallpaperTints[screenID] { return c }
        let main = displays.first(where: \.isMain)?.id ?? displays.first?.id
        return main.flatMap { wallpaperTints[$0] } ?? (screenID == nil ? wallpaperTints.values.first : nil)
    }

    /// Whether any Space currently draws with the wallpaper tint (the shell
    /// samples wallpapers only while this is true).
    public var needsWallpaperTint: Bool { settings.usesWallpaperTint }

    /// Called by the app shell with freshly sampled wallpaper colours.
    public func setWallpaperTints(_ tints: [String: RGBAColor]) {
        if wallpaperTints != tints { wallpaperTints = tints }
    }

    /// Called by the app shell when the system appearance changes.
    public func setSystemIsDark(_ dark: Bool) {
        if systemIsDark != dark { systemIsDark = dark }
    }

    /// Rows to draw on a display: the Space's items with the shared app rules.
    /// - Parameter runningLimit: at most this many running, unpinned apps get
    ///   an icon (the dock passes a smaller number when the screen is full).
    public func rows(forDisplay displayID: String? = nil, runningLimit: Int? = nil) -> [[DockEntry]] {
        let layout = space(forDisplay: displayID).layout.applying(settings.appRules)
        return layoutEngine.rows(for: layout, running: runningApps,
                                 badges: appearance.showBadges ? badges : [:],
                                 attention: attention, progress: progress, statuses: statuses, minimizedWindows: minimizedWindows,
                                 usage: usage, runningLimit: runningLimit, suggestions: suggestions, essentials: essentials,
                                 showDividers: appearance(forDisplay: displayID).showDividers,
                                 transientWidgets: shownTransientWidgets(in: layout))
    }

    // MARK: - App rules (shared by every Space and preset)

    public var appRules: DockAppRules { settings.appRules }

    private func updateAppRules(_ body: (inout DockAppRules) -> Void) {
        body(&settings.appRules)
        scheduleSave()
    }

    /// Suggested apps on or off (off: each Space's own app list, as placed).
    public func setSmartApps(_ on: Bool) { updateAppRules { $0.smartApps = on } }

    public func setSuggestedAppCount(_ n: Int) { updateAppRules { $0.suggestedAppCount = max(0, n) } }

    /// How many running apps that aren't kept or suggested get an icon.
    public func setMaxRunningApps(_ n: Int) { updateAppRules { $0.maxRunningApps = max(0, n) } }

    /// "Don't Suggest": the dock stops suggesting this app (it still shows while running).
    public func hideSuggestion(_ app: AppReference) {
        guard let key = AppUsageStats.key(for: app) else { return }
        updateAppRules { r in if !r.hiddenSuggestionKeys.contains(key) { r.hiddenSuggestionKeys.append(key) } }
    }

    public func resetHiddenSuggestions() { updateAppRules { $0.hiddenSuggestionKeys = [] } }

    /// A preset as it would look here: its widgets and look with the apps the
    /// dock shows now (the app rules are the same for every preset).
    public func previewLayout(for preset: Preset, rowMode: RowMode? = nil) -> DockLayout {
        var layout = preset.makeLayout(rowMode: rowMode)
        guard appRules.smartApps else { return layout }
        layout.apps = rows().joined().filter { $0.shelf == .apps && !$0.item.content.isMinimizedWindow }.map(\.item)
        return layout
    }

    // MARK: - Layout editing (active space unless a space id is given)

    private func editor(for spaceID: UUID) -> DockEditor {
        if let e = editors[spaceID] { return e }
        let layout = settings.spaces.first { $0.id == spaceID }?.layout ?? DockLayout()
        let e = DockEditor(layout: layout)
        editors[spaceID] = e
        return e
    }

    /// Applies a mutation through `DockEditor`. Errors are surfaced through `reportError(_:)`.
    @discardableResult
    public func edit(space spaceID: UUID? = nil, _ body: (inout DockEditor) throws -> Void) -> Bool {
        let sid = spaceID ?? settings.activeSpaceID
        var e = editor(for: sid)
        do {
            try body(&e)
        } catch {
            reportError(Self.describe(error))
            return false
        }
        editors[sid] = e
        settings.updateSpace(sid) { $0.layout = e.layout }
        scheduleSave()
        return true
    }

    /// Published (not computed from the private editors) so toolbars refresh
    /// reliably; kept in sync whenever `settings` changes.
    @Published public private(set) var canUndo = false
    @Published public private(set) var canRedo = false

    private func refreshUndoState() {
        let editor = editors[settings.activeSpaceID]
        let undo = editor?.canUndo ?? false, redo = editor?.canRedo ?? false
        if canUndo != undo { canUndo = undo }
        if canRedo != redo { canRedo = redo }
    }

    public func undo() { edit { $0.undo() } }
    public func redo() { edit { $0.redo() } }

    public func remove(_ itemID: UUID) {
        // A kept app's tile (smart dock): stop keeping it, in every Space.
        if let kept = appRules.keptApps.first(where: { DockLayoutEngine.keptEntryID(for: $0) == itemID }) {
            updateAppRules { $0.keptApps.removeAll { DockLayoutEngine.same($0, kept) } }
            return
        }
        edit { try $0.remove(id: itemID) }
    }
    public func add(_ item: DockItem, at index: Int? = nil) { edit { try $0.insert(item, at: index) } }
    public func move(_ itemID: UUID, to index: Int) { edit { try $0.move(id: itemID, to: index) } }

    /// "Keep in Dock". With suggested apps on, the app is kept in every Space
    /// (the same rules for all presets); otherwise it's added to this Space's list.
    public func pin(_ app: AppReference) {
        if appRules.smartApps {
            if !appRules.isKept(app) { updateAppRules { $0.keptApps.append(app) } }
        } else {
            let there = activeSpace.layout.apps.contains { $0.appReference.map { DockLayoutEngine.same($0, app) } ?? false }
            if !there { add(DockItem(content: .app(app))) }
        }
    }

    public func setRowMode(_ mode: RowMode) { edit { $0.setRowMode(mode) } }

    // MARK: - Appearance & behaviour

    /// Edits the appearance. If the active space has an override, that is edited instead.
    public func updateAppearance(_ body: (inout DockAppearance) -> Void) {
        if var override = settings.activeSpace.appearanceOverride {
            body(&override)
            settings.updateSpace(settings.activeSpaceID) { $0.appearanceOverride = override }
        } else {
            body(&settings.appearance)
        }
        scheduleSave()
    }

    public func setSpaceUsesOwnAppearance(_ own: Bool) {
        let global = settings.appearance
        settings.updateSpace(settings.activeSpaceID) { $0.appearanceOverride = own ? global : nil }
        scheduleSave()
    }

    public func updateBehaviour(_ body: (inout DockBehaviour) -> Void) {
        let before = settings.behaviour
        body(&settings.behaviour)
        let after = settings.behaviour
        scheduleSave()
        if before.captureWindowImages != after.captureWindowImages { services.windows.capturesWindowImages = after.captureWindowImages }
        if before.hideSystemDock != after.hideSystemDock {
            do {
                try services.systemDock.setSystemDockHidden(after.hideSystemDock)
                if after.hideSystemDock { try services.systemDock.alignHiddenDock(to: after.position) }
            }
            catch { reportError("Couldn't change the system Dock: \(error.localizedDescription)") }
        }
        if before.minimizeIntoIcon != after.minimizeIntoIcon { syncMinimizedWindowsMonitor() }
        if before.position != after.position, after.hideSystemDock {
            try? services.systemDock.alignHiddenDock(to: after.position)
        }
        if before.launchAtLogin != after.launchAtLogin {
            do { try services.launchAtLogin.setEnabled(after.launchAtLogin) }
            catch { reportError("Couldn't change Launch at Login: \(error.localizedDescription)") }
        }
    }

    // MARK: - Spaces & presets

    public func switchToSpace(_ id: UUID) {
        guard settings.spaces.contains(where: { $0.id == id }) else { return }
        settings.activeSpaceID = id
        scheduleSave()
    }

    @discardableResult
    public func addSpace(named name: String, from preset: Preset? = nil) -> DockSpace {
        var space = preset?.makeSpace() ?? DockSpace(name: name, layout: activeSpace.layout)
        space.name = name
        if preset == nil { space.id = UUID() }
        settings.spaces.append(space)
        settings.activeSpaceID = space.id
        scheduleSave()
        return space
    }

    public func duplicateSpace(_ id: UUID) {
        guard var copy = settings.spaces.first(where: { $0.id == id }) else { return }
        copy.id = UUID()
        copy.name += " Copy"
        copy.layout.apps = copy.layout.apps.map { var i = $0; i.id = UUID(); return i }
        copy.layout.widgets = copy.layout.widgets.map { var i = $0; i.id = UUID(); return i }
        settings.spaces.append(copy)
        scheduleSave()
    }

    public func renameSpace(_ id: UUID, to name: String, symbolName: String? = nil) {
        settings.updateSpace(id) { s in
            s.name = name
            if let symbolName { s.symbolName = symbolName }
        }
        scheduleSave()
    }

    public func deleteSpace(_ id: UUID) {
        guard settings.spaces.count > 1 else { reportError("You need at least one Dock Space."); return }
        editors[id] = nil
        settings.spaces.removeAll { $0.id == id }
        if settings.activeSpaceID == id { settings.activeSpaceID = settings.spaces[0].id }
        settings.displayAssignments = settings.displayAssignments.filter { $0.value != id }
        scheduleSave()
    }

    public func moveSpaces(fromOffsets: IndexSet, toOffset: Int) {
        settings.spaces.move(fromOffsets: fromOffsets, toOffset: toOffset)
        scheduleSave()
    }

    /// Applies a preset. `asNewSpace` keeps the current layout as its own Space.
    public func applyPreset(_ preset: Preset, asNewSpace: Bool = false) {
        if asNewSpace {
            var space = preset.makeSpace()
            space.appearanceOverride = preset.appearance
            settings.spaces.append(space)
            settings.activeSpaceID = space.id
        } else {
            let sid = settings.activeSpaceID
            edit(space: sid) { $0.replace(with: preset.makeLayout()) }
            settings.updateSpace(sid) { $0.presetID = preset.id }
            settings.appearance = preset.appearance
            if settings.activeSpace.appearanceOverride != nil {
                settings.updateSpace(sid) { $0.appearanceOverride = preset.appearance }
            }
        }
        scheduleSave()
    }

    public func assign(space spaceID: UUID?, toDisplay displayID: String) {
        settings.displayAssignments[displayID] = spaceID
        scheduleSave()
    }

    // MARK: - Extensions state

    public func extensionState(_ id: String) -> ExtensionUserState { settings.extensionState(id) }

    public func setExtensionState(_ id: String, _ state: ExtensionUserState) {
        settings.extensions[id] = state
        scheduleSave()
    }

    // MARK: - Live decorations from extensions

    public func setProgress(_ value: Double?, forAppBundleID bundleID: String) {
        progress[bundleID] = value.map { $0.clamped(to: 0...1) }
    }

    public func setTransientWidget(_ item: DockItem?, extensionID: String) {
        if transientWidgets[extensionID] != item { transientWidgets[extensionID] = item }
    }

    /// Transient widgets to draw in a Space: none while editing (they can't be
    /// moved or saved), and none whose widget the Space already shows, so a
    /// placed Dictation widget isn't doubled while it listens.
    func shownTransientWidgets(in layout: DockLayout) -> [DockItem] {
        guard !isEditing else { return [] }
        let placed = Set(layout.widgets.compactMap { item -> String? in
            if case .widget(let w) = item.content { return w.extensionID + "/" + w.kind }; return nil
        })
        return transientWidgets.keys.sorted().compactMap { transientWidgets[$0] }.filter { item in
            guard case .widget(let w) = item.content else { return false }
            return !placed.contains(w.extensionID + "/" + w.kind)
        }
    }

    public func setStatus(_ status: AppStatus?, forAppBundleID bundleID: String) {
        let value = status.flatMap { $0.isEmpty ? nil : $0 }
        if statuses[bundleID] != value { statuses[bundleID] = value }
    }

    /// Set by the app shell after (re)registering global shortcuts.
    public func setHotKeyProblems(_ problems: [HarborHotKeyAction: String]) {
        if hotKeyProblems != problems { hotKeyProblems = problems }
    }

    // MARK: - Minimised windows

    /// Polls minimised windows only while they are shown as dock cards.
    private func syncMinimizedWindowsMonitor() {
        if MinimizedWindowShelf.isEnabled(behaviour) {
            minimizedMonitor.setApps(runningApps)
            minimizedMonitor.start()
        } else {
            minimizedMonitor.stop()
            if !minimizedWindows.isEmpty { minimizedWindows = [] }
        }
    }

    /// Restores a minimised window shown as a dock card.
    public func restoreMinimizedWindow(_ ref: MinimizedWindowReference) {
        services.windows.focus(ref.window)
        minimizedWindows.removeAll { $0 == ref }
        minimizedMonitor.refreshSoon()
    }

    /// Asks for a fresh scan soon (after Harbor minimised or closed a window).
    public func refreshMinimizedWindowsSoon() {
        if minimizedMonitor.isRunning { minimizedMonitor.refreshSoon() }
    }

    public func setExtensionBadge(_ badge: String?, forAppBundleID bundleID: String) {
        extensionBadges[bundleID] = badge
        badges = systemBadges.merging(extensionBadges) { _, ext in ext }
    }

    // MARK: - Misc

    public func completeOnboarding() { settings.hasCompletedOnboarding = true; scheduleSave() }
    public func setDeveloperMode(_ on: Bool) { settings.developerMode = on; scheduleSave() }
    public func clearError() { lastError = nil }

    /// Surfaces a user-facing error (shown by the app shell as a banner/alert) and logs it.
    /// Every user-visible failure goes through here so it is logged consistently.
    public func reportError(_ message: String) {
        services.logger.warning(message, category: "dock")
        lastError = message
    }

    /// Replaces everything (used by import and "Reset Harbor").
    public func replaceSettings(_ new: HarborSettings) {
        editors.removeAll()
        settings = new
        syncMinimizedWindowsMonitor()
        scheduleSave()
    }

    // MARK: - Persistence

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    public func saveNow() {
        do { try store.save(settings) }
        catch { reportError("Couldn't save settings: \(error.localizedDescription)") }
    }

    private static func describe(_ error: Error) -> String {
        switch error as? DockEditError {
        case .duplicateApp(let name)?: return "\(name) is already in the dock."
        case .notRemovable?: return "That item can't be removed."
        case .itemNotFound?: return "That item no longer exists."
        case .indexOutOfRange?, .wrongShelf?: return "That item can't go there."
        case nil: return error.localizedDescription
        }
    }
}
