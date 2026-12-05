import Foundation

/// What VoiceOver says for a dock item: a short, stable label (the name) and
/// a value with the live state, so changing state doesn't re-announce the name.
public struct DockItemSpokenDescription: Equatable, Sendable {
    public var label: String
    public var value: String

    /// - Parameters:
    ///   - widgetName: the widget's catalogue name ("Weather"), for widget items.
    ///   - trashFull: whether the Trash has items, for the Trash item.
    public init(entry: DockEntry, widgetName: String? = nil, trashFull: Bool = false) {
        let d = entry.decoration
        var parts: [String] = []
        switch entry.item.content {
        case .widget(let w):
            label = "\(widgetName ?? w.kind) widget"
        case .minimizedWindow(let w):
            label = w.title.isEmpty ? "Untitled window" : w.title
            parts.append("minimised \(w.app.displayName) window")
        case .appOverflow(let o):
            label = "More open apps"
            parts.append(o.apps.count == 1 ? "stack, 1 app" : "stack, \(o.apps.count) apps")
            parts.append(o.apps.prefix(3).map(\.displayName).joined(separator: ", "))
        case .trash:
            label = "Trash"
            parts.append(trashFull ? "full" : "empty")
        case .folder(let f):
            label = f.name
            parts.append(f.apps.count == 1 ? "folder, 1 app" : "folder, \(f.apps.count) apps")
        case .stack(let s):
            label = s.name
            parts.append("stack")
        default:
            label = entry.item.displayName
        }
        if d.isLaunching { parts.append("opening") }
        else if d.isActive { parts.append("running, frontmost") }
        else if d.isRunning { parts.append("running") }
        if entry.isTransient { parts.append("not kept in Dock") }
        if let badge = d.badge.flatMap(Self.spokenBadge) { parts.append(badge) }
        if d.needsAttention { parts.append("needs attention") }
        if let p = d.progress { parts.append("\(Int((p.clamped(to: 0...1) * 100).rounded())) percent") }
        if let status = d.status {
            let spoken = [status.symbolName.flatMap(Self.spokenSymbol), status.text.isEmpty ? nil : status.text].compactMap { $0 }
            if !spoken.isEmpty { parts.append(spoken.joined(separator: " ")) }
        }
        value = parts.joined(separator: ", ")
    }

    /// "3" → "3 notifications", "1" → "1 notification", "•" → "new activity".
    public static func spokenBadge(_ badge: String) -> String? {
        let t = badge.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if let n = Int(t) { return n == 1 ? "1 notification" : "\(n) notifications" }
        if t.hasSuffix("+"), let n = Int(t.dropLast()) { return "more than \(n) notifications" }
        if t.unicodeScalars.allSatisfy({ !CharacterSet.alphanumerics.contains($0) }) { return "new activity" }
        return t
    }

    /// A few common status symbols read aloud; others are left to the text.
    public static func spokenSymbol(_ name: String) -> String? {
        if name.hasPrefix("checkmark") { return "done" }
        if name.hasPrefix("xmark") { return "failed" }
        if name.hasPrefix("exclamationmark") { return "warning" }
        if name.hasPrefix("phone") { return "call" }
        if name.hasPrefix("record") { return "recording" }
        return nil
    }
}

/// Keyboard focus inside the dock (⌃F3, then arrow keys), as pure logic.
public enum DockKeyboardNavigation {
    public enum Arrow: Sendable { case left, right, up, down }
    public enum Step: Equatable, Sendable { case previous, next, previousRow, nextRow }

    /// Arrow keys follow the dock's axis: ← → along a bottom dock, ↑ ↓ along a
    /// side dock; the other pair switches between the app and widget rows.
    public static func step(for arrow: Arrow, position: DockPosition) -> Step {
        switch (position, arrow) {
        case (.bottom, .left): return .previous
        case (.bottom, .right): return .next
        case (.bottom, .up): return .previousRow
        case (.bottom, .down): return .nextRow
        case (_, .up): return .previous
        case (_, .down): return .next
        case (_, .left): return .previousRow
        case (_, .right): return .nextRow
        }
    }

    /// The item to focus after `step` from `current` in `rows` of focusable ids.
    /// No current item focuses the first one; moving past either end stops there
    /// (the system Dock doesn't wrap either). A row change keeps the relative position.
    public static func target<ID: Hashable>(from current: ID?, step: Step, rows: [[ID]]) -> ID? {
        let rows = rows.filter { !$0.isEmpty }
        guard let first = rows.first?.first else { return nil }
        guard let current, let r = rows.firstIndex(where: { $0.contains(current) }),
              let i = rows[r].firstIndex(of: current) else { return first }
        switch step {
        case .previous: return rows[r][max(0, i - 1)]
        case .next: return rows[r][min(rows[r].count - 1, i + 1)]
        case .previousRow, .nextRow:
            let nr = step == .previousRow ? r - 1 : r + 1
            guard rows.indices.contains(nr) else { return current }
            let fraction = rows[r].count > 1 ? Double(i) / Double(rows[r].count - 1) : 0
            let ni = Int((fraction * Double(rows[nr].count - 1)).rounded())
            return rows[nr][ni]
        }
    }

    /// Destination index for "Move Left/Right" (`DockEditor.move(id:to:)`
    /// semantics: the index after removing the item). Nil at either end.
    public static func reorderDestination(from index: Int, count: Int, by delta: Int) -> Int? {
        let to = index + delta
        guard count > 1, (0..<count).contains(index), (0..<count).contains(to), to != index else { return nil }
        return to
    }
}

/// Text sizes for the dock's own labels (tooltips, status pills, pop-up rows)
/// that follow the system text size where macOS reports one.
public enum DockTextScale {
    /// Steps from extra small (0) to the largest accessibility size (11);
    /// 3 is the default "large".
    public static func factor(step: Int) -> Double {
        let table: [Double] = [0.82, 0.88, 0.94, 1, 1.12, 1.24, 1.36, 1.6, 1.9, 2.2, 2.5, 2.8]
        return table[step.clamped(to: 0...(table.count - 1))]
    }

    /// Point size for a label of `base` points, capped so a tooltip never grows
    /// taller than the icon it labels.
    public static func size(base: Double, step: Int, iconSize: Double? = nil) -> Double {
        let scaled = base * factor(step: step)
        guard let iconSize else { return scaled }
        return min(scaled, max(base, iconSize * 0.6))
    }
}

/// Arrow keys inside a pop-up (folder grid, stack grid or list, window
/// previews), as pure logic over item indices laid out in rows of `columns`.
public enum PopupKeyboardNavigation {
    /// The index to focus after `arrow` from `current`. No current item focuses
    /// the first. Left/right move along the reading order (and wrap to the
    /// previous/next row, like Finder's icon view); up/down move a whole row and
    /// stop at the edges. A list is one column; a strip of cards is one row
    /// (`columns >= count`).
    public static func target(from current: Int?, arrow: DockKeyboardNavigation.Arrow, count: Int, columns: Int) -> Int? {
        guard count > 0 else { return nil }
        guard let current, (0..<count).contains(current) else { return 0 }
        let columns = max(1, columns)
        switch arrow {
        case .left: return max(0, current - 1)
        case .right: return min(count - 1, current + 1)
        case .up: return current - columns >= 0 ? current - columns : current
        case .down:
            if current + columns < count { return current + columns }
            // A shorter last row: go to its last item when there is one below.
            let lastRowStart = ((count - 1) / columns) * columns
            return current < lastRowStart ? count - 1 : current
        }
    }
}
