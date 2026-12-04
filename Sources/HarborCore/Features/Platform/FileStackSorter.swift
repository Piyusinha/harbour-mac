import Foundation

/// Sorting and trimming of stack contents (pure, shared by the real and fake services).
public enum FileStackSorter {
    /// Hidden and housekeeping files that never show in a stack.
    public static func isVisible(name: String) -> Bool {
        !name.hasPrefix(".") && name != "Icon\r" && !name.hasSuffix(".download") && !name.hasSuffix(".crdownload") && !name.hasSuffix(".part")
    }

    public static func sorted(_ entries: [FileEntry], by sort: StackSort, limit: Int? = nil) -> [FileEntry] {
        let visible = entries.filter { isVisible(name: $0.name) }
        let ordered: [FileEntry]
        switch sort {
        case .dateAdded:
            ordered = visible.sorted { lhs, rhs in
                let l = lhs.dateAdded ?? lhs.dateModified ?? .distantPast
                let r = rhs.dateAdded ?? rhs.dateModified ?? .distantPast
                return l != r ? l > r : lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        case .dateModified:
            ordered = visible.sorted { lhs, rhs in
                let l = lhs.dateModified ?? .distantPast, r = rhs.dateModified ?? .distantPast
                return l != r ? l > r : lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        case .name:
            ordered = visible.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .kind:
            ordered = visible.sorted { lhs, rhs in
                let l = lhs.isDirectory ? "" : (lhs.kind ?? (lhs.name as NSString).pathExtension.lowercased())
                let r = rhs.isDirectory ? "" : (rhs.kind ?? (rhs.name as NSString).pathExtension.lowercased())
                return l != r ? l < r : lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        case .size:
            ordered = visible.sorted { $0.size != $1.size ? $0.size > $1.size : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        guard let limit, limit > 0 else { return ordered }
        return Array(ordered.prefix(limit))
    }

    /// Resolves a leading `~` against a home directory.
    public static func expand(path: String, home: String = NSHomeDirectory()) -> String {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return (home as NSString).appendingPathComponent(String(path.dropFirst(2))) }
        return path
    }

    /// Picks the display style for `.automatic`: few items fan, many go to a grid.
    public static func resolvedDisplay(_ display: StackDisplay, itemCount: Int) -> StackDisplay {
        guard display == .automatic else { return display }
        return itemCount <= 8 ? .fan : .grid
    }
}
