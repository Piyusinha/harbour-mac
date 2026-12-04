import Foundation

/// Reads the apps pinned in the macOS Dock (`com.apple.dock` → `persistent-apps`)
/// so first run can start from the user's existing Dock.
///
/// The plist shape is undocumented but long-stable:
/// `[{ "tile-data": { "bundle-identifier": "...", "file-label": "...",
///    "file-data": { "_CFURLString": "file:///Applications/Safari.app/" } },
///    "tile-type": "file-tile" }]`
public enum SystemDockImporter {
    public static func apps(fromPersistentApps raw: [Any]) -> [AppReference] {
        var seen = Set<String>()
        var out: [AppReference] = []
        for case let tile as [String: Any] in raw {
            let type = tile["tile-type"] as? String
            guard type == nil || type == "file-tile" else { continue }
            guard let data = tile["tile-data"] as? [String: Any] else { continue }
            let bundleID = (data["bundle-identifier"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            var path: String?
            if let fileData = data["file-data"] as? [String: Any], let s = fileData["_CFURLString"] as? String {
                if let url = URL(string: s), url.isFileURL {
                    path = url.path
                } else if s.hasPrefix("/") {
                    path = s
                }
            }
            if let p = path, p.hasSuffix("/") && p.count > 1 { path = String(p.dropLast()) }
            guard bundleID != nil || path != nil else { continue }
            let label = (data["file-label"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                ?? path.map { (($0 as NSString).lastPathComponent as NSString).deletingPathExtension }
                ?? bundleID ?? "App"
            let ref = AppReference(bundleIdentifier: bundleID, path: bundleID == nil ? path : nil, displayName: label)
            guard seen.insert(ref.key.lowercased()).inserted else { continue }
            out.append(ref)
        }
        return out
    }

    /// Replaces the apps of a layout with the imported apps, keeping folders,
    /// stacks, Trash and widgets.
    public static func layout(_ layout: DockLayout, replacingAppsWith apps: [AppReference]) -> DockLayout {
        guard !apps.isEmpty else { return layout }
        var l = layout
        let others = l.apps.filter { $0.appReference == nil }
        let hasDividerBeforeTail = others.first?.content.isDivider ?? false
        var newApps = apps.map { DockItem(content: .app($0)) }
        if !hasDividerBeforeTail && !others.isEmpty { newApps.append(.divider) }
        l.apps = newApps + others
        return DockEditor.normalized(l)
    }
}

/// Text payload used when dragging a widget preview from the gallery onto the
/// dock: `harbor-widget:<extensionID>|<kind>|<S|M|L>`.
public struct WidgetDragPayload: Hashable, Sendable {
    public static let prefix = "harbor-widget:"
    public var extensionID: String
    public var kind: String
    public var size: WidgetSize

    public init(extensionID: String, kind: String, size: WidgetSize) {
        self.extensionID = extensionID; self.kind = kind; self.size = size
    }

    public var stringValue: String { Self.prefix + [extensionID, kind, size.rawValue].joined(separator: "|") }

    public init?(string: String) {
        guard string.hasPrefix(Self.prefix) else { return nil }
        let parts = string.dropFirst(Self.prefix.count).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, !parts[0].isEmpty, !parts[1].isEmpty, let size = WidgetSize(rawValue: parts[2]) else { return nil }
        self.init(extensionID: parts[0], kind: parts[1], size: size)
    }

    public func makeItem() -> DockItem {
        DockItem(content: .widget(WidgetInstance(extensionID: extensionID, kind: kind, size: size)))
    }
}
