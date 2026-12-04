import Foundation

/// One rendered slot in a dock row.
public struct DockEntry: Hashable, Identifiable, Sendable {
    public var item: DockItem
    /// True for running apps that are not pinned (shown after the pinned apps).
    public var isTransient: Bool
    public var decoration: AppDecoration
    public var shelf: DockLayout.Shelf

    public init(item: DockItem, isTransient: Bool = false, decoration: AppDecoration = .none, shelf: DockLayout.Shelf) {
        self.item = item; self.isTransient = isTransient; self.decoration = decoration; self.shelf = shelf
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
                     showWidgets: Bool = true) -> [[DockEntry]] {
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
        let pinnedRefs = layout.apps.compactMap { $0.appReference }
        let folderRefs = layout.apps.compactMap { item -> [AppReference]? in
            if case .folder(let f) = item.content { return f.apps }; return nil
        }.flatMap { $0 }
        let tailStart = layout.apps.firstIndex { item in
            switch item.content { case .divider, .stack, .trash: return true; default: return false }
        } ?? layout.apps.count

        for (i, item) in layout.apps.enumerated() {
            if i == tailStart && layout.showRunningApps {
                appEntries.append(contentsOf: transientEntries(running: running, pinned: pinnedRefs + folderRefs, decoration: decoration))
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
            appEntries.append(contentsOf: transientEntries(running: running, pinned: pinnedRefs + folderRefs, decoration: decoration))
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

        let widgetEntries = showWidgets ? layout.widgets.map { DockEntry(item: $0, shelf: .widgets) } : []

        switch layout.rowMode {
        case .two:
            return widgetEntries.isEmpty ? [appEntries] : [appEntries, widgetEntries]
        case .one:
            guard !widgetEntries.isEmpty else { return [appEntries] }
            let divider = DockEntry(item: DockItem(id: UUID.deterministic(from: "one-row-divider"), content: .divider), shelf: .widgets)
            return [widgetEntries + [divider] + appEntries]
        }
    }

    private func transientEntries(running: [RunningAppInfo], pinned: [AppReference], decoration: (AppReference) -> AppDecoration) -> [DockEntry] {
        running
            .filter { app in !pinned.contains { app.matches($0) } }
            .sorted { ($0.launchDate ?? .distantPast) < ($1.launchDate ?? .distantPast) }
            .map { app in
                let ref = app.reference
                return DockEntry(item: DockItem(id: Self.transientID(for: app), content: .app(ref), isPinned: false),
                                 isTransient: true, decoration: decoration(ref), shelf: .apps)
            }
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
