import Foundation

/// A platform-neutral snapshot of one tile in the system Dock's AX tree.
public struct DockTileSnapshot: Hashable, Sendable {
    /// AXSubrole, e.g. "AXApplicationDockItem", "AXFolderDockItem", "AXTrashDockItem".
    public var subrole: String?
    public var title: String?
    /// AXURL of the item (file URL of the .app).
    public var url: String?
    /// AXStatusLabel: the badge text ("3", "•") when present.
    public var statusLabel: String?
    /// AXIsApplicationRunning.
    public var isRunning: Bool?

    public init(subrole: String?, title: String?, url: String?, statusLabel: String?, isRunning: Bool? = nil) {
        self.subrole = subrole; self.title = title; self.url = url; self.statusLabel = statusLabel; self.isRunning = isRunning
    }
}

/// Turns system Dock tiles into badges keyed by bundle identifier.
public enum DockTileParsing {
    public static let applicationSubrole = "AXApplicationDockItem"

    /// - Parameter bundleID: resolves an app URL/path to its bundle identifier.
    public static func badges(from tiles: [DockTileSnapshot], bundleID: (String) -> String?) -> [String: String] {
        var result: [String: String] = [:]
        for tile in tiles where tile.subrole == nil || tile.subrole == applicationSubrole {
            guard let label = tile.statusLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty,
                  let url = tile.url, let path = filePath(fromURLString: url), let id = bundleID(path) else { continue }
            result[id] = label
        }
        return result
    }

    /// Accepts "file:///Applications/Mail.app/" or a bare path.
    public static func filePath(fromURLString s: String) -> String? {
        if s.hasPrefix("/") { return s }
        guard let url = URL(string: s), url.isFileURL else { return nil }
        var p = url.path
        if p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p.isEmpty ? nil : p
    }

    /// Short badge text for display ("1234" → "999+").
    public static func displayBadge(_ label: String, maxDigits: Int = 3) -> String {
        guard let n = Int(label), String(n).count > maxDigits else { return label }
        return String(repeating: "9", count: maxDigits) + "+"
    }
}
