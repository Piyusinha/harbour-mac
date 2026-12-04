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
        bindServices()
        syncMinimizedWindowsMonitor()
    }

    private func bindServices() {
        services.runningApps.subscribe { [weak self] apps in
            Task { @MainActor in
                guard let self else { return }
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

    /// Rows to draw on a display.
    public func rows(forDisplay displayID: String? = nil) -> [[DockEntry]] {
        layoutEngine.rows(for: space(forDisplay: displayID).layout, running: runningApps, badges: appearance.showBadges ? badges : [:],
                          attention: attention, progress: progress, statuses: statuses, minimizedWindows: minimizedWindows)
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

    public func remove(_ itemID: UUID) { edit { try $0.remove(id: itemID) } }
    public func add(_ item: DockItem, at index: Int? = nil) { edit { try $0.insert(item, at: index) } }
    public func move(_ itemID: UUID, to index: Int) { edit { try $0.move(id: itemID, to: index) } }

    /// Pins a running (transient) app.
    public func pin(_ app: AppReference) { add(DockItem(content: .app(app))) }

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
        if before.hideSystemDock != after.hideSystemDock {
            do { try services.systemDock.setSystemDockHidden(after.hideSystemDock) }
            catch { reportError("Couldn't change the system Dock: \(error.localizedDescription)") }
        }
        if before.minimizeIntoIcon != after.minimizeIntoIcon { syncMinimizedWindowsMonitor() }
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
