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

    public init(rowMode: RowMode = .two, apps: [DockItem] = [], widgets: [DockItem] = [], showRunningApps: Bool = true, showRecentApps: Bool = false) {
        self.rowMode = rowMode; self.apps = apps; self.widgets = widgets
        self.showRunningApps = showRunningApps; self.showRecentApps = showRecentApps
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
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DockLayout()
        rowMode = try c.decodeIfPresent(RowMode.self, forKey: .rowMode) ?? d.rowMode
        apps = try c.decodeIfPresent([DockItem].self, forKey: .apps) ?? d.apps
        widgets = try c.decodeIfPresent([DockItem].self, forKey: .widgets) ?? d.widgets
        showRunningApps = try c.decodeIfPresent(Bool.self, forKey: .showRunningApps) ?? d.showRunningApps
        showRecentApps = try c.decodeIfPresent(Bool.self, forKey: .showRecentApps) ?? d.showRecentApps
    }
}
