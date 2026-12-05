import Foundation

/// The arrangement of items in the dock.
///
/// Items are kept in two shelves: `apps` (apps, folders, stacks, Trash) and
/// `widgets`. In two-row mode apps sit on top and widgets below (as designed);
/// in one-row mode the shelves are merged: widgets, divider, apps.
public struct DockLayout: Codable, Hashable, Sendable {
    public var rowMode: RowMode
    public var apps: [DockItem]
    public var widgets: [DockItem]
    /// Show running-but-unpinned apps after the pinned ones (like the system Dock).
    public var showRunningApps: Bool
    /// Show a "recent apps" section.
    public var showRecentApps: Bool
    /// Most running-but-unpinned apps shown as icons; the rest go into one
    /// stack tile (fewer when the screen is too narrow). Finder never counts.
    public var maxRunningApps: Int

    public static let defaultMaxRunningApps = 5

    /// Smart dock: instead of a fixed list, show Finder, the essentials, the
    /// apps you keep, and the apps you use most (from macOS's usage history and
    /// what Harbor sees). Pinned apps that aren't kept are only candidates.
    public var smartApps: Bool
    /// How many suggested apps the smart dock shows.
    public var suggestedAppCount: Int
    /// Apps the user chose to keep (Keep in Dock) while the smart dock is on: always shown.
    /// Drawn from `HarborSettings.appRules` (shared by every Space); see `applying(_:)`.
    public var keptApps: [AppReference]
    /// Apps the user chose not to have suggested.
    public var hiddenSuggestionKeys: [String]

    public static let defaultSuggestedAppCount = 8

    public init(rowMode: RowMode = .two, apps: [DockItem] = [], widgets: [DockItem] = [], showRunningApps: Bool = true, showRecentApps: Bool = false,
                maxRunningApps: Int = DockLayout.defaultMaxRunningApps, smartApps: Bool = false,
                suggestedAppCount: Int = DockLayout.defaultSuggestedAppCount, keptApps: [AppReference] = [], hiddenSuggestionKeys: [String] = []) {
        self.rowMode = rowMode; self.apps = apps; self.widgets = widgets
        self.showRunningApps = showRunningApps; self.showRecentApps = showRecentApps
        self.maxRunningApps = max(0, maxRunningApps)
        self.smartApps = smartApps; self.suggestedAppCount = max(0, suggestedAppCount)
        self.keptApps = keptApps; self.hiddenSuggestionKeys = hiddenSuggestionKeys
    }

    public enum Shelf: String, Codable, Hashable, Sendable, CaseIterable { case apps, widgets }

    public subscript(shelf: Shelf) -> [DockItem] {
        get { shelf == .apps ? apps : widgets }
        set { if shelf == .apps { apps = newValue } else { widgets = newValue } }
    }

    public var allItems: [DockItem] { apps + widgets }

    public func shelf(containing id: UUID) -> (Shelf, Int)? {
        if let i = apps.firstIndex(where: { $0.id == id }) { return (.apps, i) }
        if let i = widgets.firstIndex(where: { $0.id == id }) { return (.widgets, i) }
        return nil
    }
}

// Missing keys fall back to the memberwise defaults; unknown keys are ignored.
extension DockLayout {
    private enum LegacyKeys: String, CodingKey { case keptAppKeys }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DockLayout()
        rowMode = try c.decodeIfPresent(RowMode.self, forKey: .rowMode) ?? d.rowMode
        apps = try c.decodeIfPresent([DockItem].self, forKey: .apps) ?? d.apps
        widgets = try c.decodeIfPresent([DockItem].self, forKey: .widgets) ?? d.widgets
        showRunningApps = try c.decodeIfPresent(Bool.self, forKey: .showRunningApps) ?? d.showRunningApps
        showRecentApps = try c.decodeIfPresent(Bool.self, forKey: .showRecentApps) ?? d.showRecentApps
        maxRunningApps = max(0, try c.decodeIfPresent(Int.self, forKey: .maxRunningApps) ?? d.maxRunningApps)
        // Saved layouts from before the smart dock existed switch to it.
        smartApps = try c.decodeIfPresent(Bool.self, forKey: .smartApps) ?? true
        suggestedAppCount = max(0, try c.decodeIfPresent(Int.self, forKey: .suggestedAppCount) ?? d.suggestedAppCount)
        if let kept = try c.decodeIfPresent([AppReference].self, forKey: .keptApps) {
            keptApps = kept
        } else {
            // Before 2026-12-05 kept apps were stored as keys; resolve them from the layout's items.
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            let keys = (try? legacy.decodeIfPresent([String].self, forKey: .keptAppKeys)) ?? []
            let refs = apps.compactMap(\.appReference)
            keptApps = keys.compactMap { key in refs.first { AppUsageStats.key(for: $0) == key } }
        }
        hiddenSuggestionKeys = try c.decodeIfPresent([String].self, forKey: .hiddenSuggestionKeys) ?? []
    }
}
