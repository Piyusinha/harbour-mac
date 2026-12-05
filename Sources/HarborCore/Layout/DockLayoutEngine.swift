import Foundation

/// One rendered slot in a dock row.
public struct DockEntry: Hashable, Identifiable, Sendable {
    public var item: DockItem
    /// True for running apps that are not pinned (shown after the pinned apps).
    public var isTransient: Bool
    public var decoration: AppDecoration
    public var shelf: DockLayout.Shelf
    /// Shown by the smart dock because you use it a lot (offers "Don't Suggest").
    public var isSuggested: Bool

    public init(item: DockItem, isTransient: Bool = false, decoration: AppDecoration = .none, shelf: DockLayout.Shelf, isSuggested: Bool = false) {
        self.item = item; self.isTransient = isTransient; self.decoration = decoration; self.shelf = shelf; self.isSuggested = isSuggested
    }
    public var id: UUID { item.id }
}

/// Turns the persisted `DockLayout` plus live state into rows to draw.
/// Pure and deterministic so it is unit tested.
public struct DockLayoutEngine: Sendable {
    public init() {}

    /// Stable synthetic id for a transient (running, unpinned) app so SwiftUI
    /// animations don't restart every refresh.
    public static func transientID(for app: RunningAppInfo) -> UUID {
        let key = app.bundleIdentifier ?? app.path ?? "pid-\(app.processID)"
        return UUID.deterministic(from: "transient:" + key)
    }

    public func rows(for layout: DockLayout,
                     running: [RunningAppInfo],
                     badges: [String: String] = [:],
                     attention: Set<String> = [],
                     progress: [String: Double] = [:],
                     statuses: [String: AppStatus] = [:],
                     minimizedWindows: [MinimizedWindowReference] = [],
                     showWidgets: Bool = true,
                     usage: AppUsageStats = AppUsageStats(),
                     now: Date = Date(),
                     runningLimit: Int? = nil,
                     suggestions: [AppSuggestion] = [],
                     essentials: [AppReference] = [],
                     showDividers: Bool = true,
                     transientWidgets: [DockItem] = []) -> [[DockEntry]] {
        func decoration(for ref: AppReference) -> AppDecoration {
            let match = running.first { $0.matches(ref) }
            let key = ref.bundleIdentifier ?? ref.path ?? ""
            return AppDecoration(isRunning: match != nil, isActive: match?.isActive ?? false, badge: badges[key],
                                 needsAttention: attention.contains(key), isLaunching: match.map { !$0.isFinishedLaunching } ?? false,
                                 progress: progress[key], status: statuses[key].flatMap { $0.isEmpty ? nil : $0 })
        }

        // Pinned apps up to the first divider/stack/trash form the "apps" section;
        // transient running apps are inserted at the end of that section.
        var appEntries: [DockEntry] = []
        if layout.smartApps {
            appEntries = smartAppEntries(layout: layout, running: running, usage: usage, now: now, runningLimit: runningLimit,
                                         suggestions: suggestions, essentials: essentials, badges: badges, attention: attention,
                                         decoration: decoration)
        } else {
        let pinnedRefs = layout.apps.compactMap { $0.appReference }
        let folderRefs = layout.apps.compactMap { item -> [AppReference]? in
            if case .folder(let f) = item.content { return f.apps }; return nil
        }.flatMap { $0 }
        let tailStart = layout.apps.firstIndex { item in
            switch item.content { case .divider, .stack, .trash: return true; default: return false }
        } ?? layout.apps.count

        // Finder always leads the dock (like the system Dock), pinned or not.
        let finderPinned = pinnedRefs.contains { $0.bundleIdentifier?.lowercased() == Self.finderBundleID }
        if !finderPinned {
            let ref = running.first { $0.bundleIdentifier?.lowercased() == Self.finderBundleID }?.reference ?? Self.finder
            appEntries.append(DockEntry(item: DockItem(id: Self.finderEntryID, content: .app(ref), isPinned: false),
                                        isTransient: true, decoration: decoration(for: ref), shelf: .apps))
        }
        let limit = max(0, min(layout.maxRunningApps, runningLimit ?? Int.max))
        let transients = {
            transientEntries(running: running, pinned: pinnedRefs + folderRefs + [Self.finder], limit: limit,
                             usage: usage, now: now, badges: badges, attention: attention, decoration: decoration)
        }

        for (i, item) in layout.apps.enumerated() {
            if i == tailStart && layout.showRunningApps {
                appEntries.append(contentsOf: transients())
            }
            var entry = DockEntry(item: item, shelf: .apps)
            if let ref = item.appReference { entry.decoration = decoration(for: ref) }
            if case .folder(let f) = item.content {
                // A folder shows a dot if any of its apps runs.
                entry.decoration.isRunning = f.apps.contains { r in running.contains { $0.matches(r) } }
            }
            appEntries.append(entry)
        }
        if tailStart == layout.apps.count && layout.showRunningApps {
            appEntries.append(contentsOf: transients())
        }
        // The Trash always ends the dock.
        if !layout.apps.contains(where: { $0.content.isTrash }) {
            appEntries.append(DockEntry(item: DockItem(id: UUID.deterministic(from: "fixed-trash"), content: .trash, isPinned: false),
                                        isTransient: true, shelf: .apps))
        }
        }

        if !minimizedWindows.isEmpty {
            let place = MinimizedWindowShelf.placement(in: appEntries.map(\.item.content))
            var cards = minimizedWindows.map {
                DockEntry(item: DockItem(id: $0.entryID, content: .minimizedWindow($0), isPinned: false), isTransient: true, shelf: .apps)
            }
            if place.needsDivider {
                let divider = DockItem(id: UUID.deterministic(from: "minimized-windows-divider"), content: .divider, isPinned: false)
                cards.insert(DockEntry(item: divider, isTransient: true, shelf: .apps), at: 0)
            }
            appEntries.insert(contentsOf: cards, at: place.index)
        }

        if !showDividers { appEntries.removeAll { $0.item.content.isDivider } }
        // Widgets an extension shows for a while (Dictation while it listens) lead the
        // widget group. They are live state, never saved, and appear even with widgets off.
        let shownTransients = transientWidgets.filter { $0.content.isWidget }
            .map { DockEntry(item: $0, isTransient: true, shelf: .widgets) }
        let widgetEntries = shownTransients + (showWidgets ? layout.widgets.map { DockEntry(item: $0, shelf: .widgets) } : [])
            .filter { showDividers || !$0.item.content.isDivider }

        switch layout.rowMode {
        case .two:
            return widgetEntries.isEmpty ? [appEntries] : [appEntries, widgetEntries]
        case .one:
            guard !widgetEntries.isEmpty else { return [appEntries] }
            guard showDividers else { return [widgetEntries + appEntries] }
            let divider = DockEntry(item: DockItem(id: UUID.deterministic(from: "one-row-divider"), content: .divider), shelf: .widgets)
            return [widgetEntries + [divider] + appEntries]
        }
    }

    /// The smart dock's app section:
    ///
    ///     Finder · essentials (Apps) · kept apps · suggested apps · other running
    ///     apps (a few, the rest in the overflow stack) · folders · divider · stacks · Trash
    ///
    /// Pinned apps that aren't kept don't get a place of their own; they show
    /// when you actually use them, like any other suggestion.
    func smartAppEntries(layout: DockLayout, running: [RunningAppInfo], usage: AppUsageStats, now: Date, runningLimit: Int?,
                         suggestions: [AppSuggestion], essentials: [AppReference],
                         badges: [String: String], attention: Set<String>,
                         decoration: (AppReference) -> AppDecoration) -> [DockEntry] {
        var shown: [AppReference] = []
        func isShown(_ ref: AppReference) -> Bool { shown.contains { Self.same($0, ref) } }
        /// The running instance's reference has the app's real name.
        func live(_ ref: AppReference) -> AppReference { running.first { $0.matches(ref) }?.reference ?? ref }
        var entries: [DockEntry] = []

        // Finder, then the essentials.
        let finderRef = live(Self.finder)
        entries.append(DockEntry(item: DockItem(id: Self.finderEntryID, content: .app(finderRef), isPinned: false),
                                 isTransient: true, decoration: decoration(finderRef), shelf: .apps))
        shown.append(Self.finder)
        for ref in essentials where !isShown(ref) {
            let r = live(ref)
            entries.append(DockEntry(item: DockItem(id: UUID.deterministic(from: "essential:" + ref.key), content: .app(r), isPinned: false),
                                     isTransient: true, decoration: decoration(r), shelf: .apps))
            shown.append(ref)
        }

        // Apps you chose to keep, in the order you kept them, in every Space.
        for keptRef in layout.keptApps where !isShown(keptRef) {
            let r = live(keptRef)
            let item = DockItem(id: Self.keptEntryID(for: keptRef), content: .app(r), isPinned: true)
            entries.append(DockEntry(item: item, decoration: decoration(r), shelf: .apps))
            shown.append(keptRef)
        }

        // The apps you use most, steadiest habits first so they don't reshuffle.
        let hidden = Set(layout.hiddenSuggestionKeys)
        let picks = suggestions
            .filter { s in !isShown(s.app) && !(AppUsageStats.key(for: s.app).map(hidden.contains) ?? false) }
            .prefix(layout.suggestedAppCount)
            .sorted { a, b in
                if abs(a.habit - b.habit) > 1e-9 { return a.habit > b.habit }
                return a.app.displayName.localizedCaseInsensitiveCompare(b.app.displayName) == .orderedAscending
            }
        for s in picks {
            let r = live(s.app)
            entries.append(DockEntry(item: DockItem(id: UUID.deterministic(from: "suggested:" + (AppUsageStats.key(for: s.app) ?? s.app.key)),
                                                    content: .app(r), isPinned: false),
                                     isTransient: true, decoration: decoration(r), shelf: .apps, isSuggested: true))
            shown.append(s.app)
        }

        // Folders and extension items you placed keep their place.
        let tailStart = layout.apps.firstIndex { item in
            switch item.content { case .divider, .stack, .trash: return true; default: return false }
        } ?? layout.apps.count
        let middle = layout.apps[..<tailStart].filter { item in
            switch item.content { case .folder, .extensionItem, .spacer: return true; default: return false }
        }

        // Other running apps: a few as icons, the rest in the stack.
        if layout.showRunningApps {
            let limit = max(0, min(layout.maxRunningApps, runningLimit ?? Int.max))
            entries.append(contentsOf: transientEntries(running: running, pinned: shown, limit: limit, usage: usage, now: now,
                                                        badges: badges, attention: attention, decoration: decoration))
        }
        for item in middle {
            var entry = DockEntry(item: item, shelf: .apps)
            if case .folder(let f) = item.content {
                entry.decoration.isRunning = f.apps.contains { r in running.contains { $0.matches(r) } }
            }
            entries.append(entry)
        }

        // Divider, stacks (Downloads) and Trash, as placed; Trash always.
        for item in layout.apps[tailStart...] { entries.append(DockEntry(item: item, shelf: .apps)) }
        if !layout.apps.contains(where: { $0.content.isTrash }) {
            entries.append(DockEntry(item: DockItem(id: UUID.deterministic(from: "fixed-trash"), content: .trash, isPinned: false),
                                     isTransient: true, shelf: .apps))
        }
        return entries
    }

    /// Stable id of a kept app's tile (the same in every Space).
    public static func keptEntryID(for app: AppReference) -> UUID {
        UUID.deterministic(from: "kept:" + (AppUsageStats.key(for: app) ?? app.key))
    }

    public static func same(_ a: AppReference, _ b: AppReference) -> Bool {
        if let x = a.bundleIdentifier, let y = b.bundleIdentifier { return x.caseInsensitiveCompare(y) == .orderedSame }
        if let x = a.path, let y = b.path { return (x as NSString).standardizingPath == (y as NSString).standardizingPath }
        return a.displayName == b.displayName
    }

    public static let finderBundleID = "com.apple.finder"
    static let finder = AppReference(bundleIdentifier: "com.apple.finder", path: "/System/Library/CoreServices/Finder.app", displayName: "Finder")
    public static let finderEntryID = UUID.deterministic(from: "fixed-finder")
    /// Stable id of the overflow stack tile.
    public static let overflowEntryID = UUID.deterministic(from: "running-apps-overflow")

    /// Running, unpinned apps: up to `limit` as icons (in launch order, so they
    /// don't jump around), the rest in one stack tile.
    ///
    /// Which apps get an icon: the frontmost app always does, then the most
    /// used (decaying usage score), then the most recently used, then the
    /// newest. The stack lists the rest most recently used first.
    func transientEntries(running: [RunningAppInfo], pinned: [AppReference], limit: Int,
                          usage: AppUsageStats, now: Date,
                          badges: [String: String], attention: Set<String>,
                          decoration: (AppReference) -> AppDecoration) -> [DockEntry] {
        let candidates = running.filter { app in !pinned.contains { app.matches($0) } }
        func entry(_ app: RunningAppInfo) -> DockEntry {
            let ref = app.reference
            return DockEntry(item: DockItem(id: Self.transientID(for: app), content: .app(ref), isPinned: false),
                             isTransient: true, decoration: decoration(ref), shelf: .apps)
        }
        let byLaunch: (RunningAppInfo, RunningAppInfo) -> Bool = { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
        guard candidates.count > limit else { return candidates.sorted(by: byLaunch).map(entry) }

        let ranked = candidates.sorted { a, b in
            if a.isActive != b.isActive { return a.isActive }
            let ka = AppUsageStats.key(for: a), kb = AppUsageStats.key(for: b)
            let sa = usage.score(for: ka, at: now), sb = usage.score(for: kb, at: now)
            if abs(sa - sb) > 1e-9 { return sa > sb }
            let la = usage.lastUsed(ka) ?? .distantPast, lb = usage.lastUsed(kb) ?? .distantPast
            if la != lb { return la > lb }
            return (a.launchDate ?? .distantPast) > (b.launchDate ?? .distantPast)
        }
        let shown = ranked.prefix(limit).sorted(by: byLaunch)
        let hidden = ranked.dropFirst(limit).sorted { a, b in
            let la = usage.lastUsed(AppUsageStats.key(for: a)) ?? a.launchDate ?? .distantPast
            let lb = usage.lastUsed(AppUsageStats.key(for: b)) ?? b.launchDate ?? .distantPast
            return la > lb
        }
        let refs = hidden.map(\.reference)
        var deco = AppDecoration(isRunning: true)
        deco.needsAttention = refs.contains { attention.contains($0.bundleIdentifier ?? $0.path ?? "") }
        let badgeCount = refs.compactMap { badges[$0.bundleIdentifier ?? $0.path ?? ""] }.count
        if badgeCount > 0 { deco.badge = "\(badgeCount)" }
        let overflow = DockEntry(item: DockItem(id: Self.overflowEntryID, content: .appOverflow(AppOverflow(apps: refs)), isPinned: false),
                                 isTransient: true, decoration: deco, shelf: .apps)
        return shown.map(entry) + [overflow]
    }
}

extension UUID {
    /// A name-based UUID (FNV-1a folded into 128 bits). Not RFC 4122 v5, but
    /// stable across launches, which is all we need for view identity.
    public static func deterministic(from string: String) -> UUID {
        var h1: UInt64 = 0xcbf29ce484222325, h2: UInt64 = 0x84222325cbf29ce4
        for b in string.utf8 {
            h1 = (h1 ^ UInt64(b)) &* 0x100000001b3
            h2 = (h2 ^ UInt64(b)) &* 0x100000001b3 &+ 0x9e3779b97f4a7c15
        }
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 { bytes[i] = UInt8((h1 >> (UInt64(i) * 8)) & 0xFF); bytes[8 + i] = UInt8((h2 >> (UInt64(i) * 8)) & 0xFF) }
        bytes[6] = (bytes[6] & 0x0F) | 0x50; bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
