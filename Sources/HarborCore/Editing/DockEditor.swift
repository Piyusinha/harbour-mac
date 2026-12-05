import Foundation

public enum DockEditError: Error, Equatable, Sendable {
    case itemNotFound
    case notRemovable
    case wrongShelf
    case duplicateApp(String)
    case indexOutOfRange
}

/// All mutations of a `DockLayout` go through this type so invariants hold:
/// - Trash is always the last item on the apps shelf and cannot be removed.
/// - Widgets only live on the widgets shelf; apps/folders/stacks on the apps shelf.
/// - An app is pinned at most once.
/// - Consecutive or edge dividers are collapsed.
/// It also keeps an undo/redo history for edit mode.
public struct DockEditor: Sendable {
    public private(set) var layout: DockLayout
    private var undoStack: [DockLayout] = []
    private var redoStack: [DockLayout] = []
    public var historyLimit = 50

    public init(layout: DockLayout) {
        self.layout = DockEditor.normalized(layout)
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public mutating func undo() {
        guard let prev = undoStack.popLast() else { return }
        redoStack.append(layout); layout = prev
    }

    public mutating func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(layout); layout = next
    }

    private mutating func commit(_ body: (inout DockLayout) throws -> Void) rethrows {
        var copy = layout
        try body(&copy)
        copy = DockEditor.normalized(copy)
        guard copy != layout else { return }
        undoStack.append(layout)
        if undoStack.count > historyLimit { undoStack.removeFirst(undoStack.count - historyLimit) }
        redoStack.removeAll()
        layout = copy
    }

    static func shelf(for content: DockItemContent) -> DockLayout.Shelf {
        content.isWidget ? .widgets : .apps
    }

    /// Inserts an item. `index` nil = append (before the trailing section for apps).
    public mutating func insert(_ item: DockItem, at index: Int? = nil) throws {
        if item.content.isMinimizedWindow { throw DockEditError.wrongShelf }
        let shelf = Self.shelf(for: item.content)
        if let ref = item.appReference, layout.apps.contains(where: { $0.appReference?.key == ref.key }) {
            throw DockEditError.duplicateApp(ref.displayName)
        }
        if item.content.isTrash, layout.apps.contains(where: { $0.content.isTrash }) { return }
        try commit { l in
            var items = l[shelf]
            let defaultIndex: Int
            if shelf == .apps {
                defaultIndex = items.firstIndex { if case .divider = $0.content { return true }; return $0.content.isTrash } ?? items.count
            } else { defaultIndex = items.count }
            let i = index ?? defaultIndex
            guard (0...items.count).contains(i) else { throw DockEditError.indexOutOfRange }
            items.insert(item, at: i)
            l[shelf] = items
        }
    }

    public mutating func remove(id: UUID) throws {
        guard let (shelf, i) = layout.shelf(containing: id) else { throw DockEditError.itemNotFound }
        guard layout[shelf][i].content.isRemovable else { throw DockEditError.notRemovable }
        commit { l in l[shelf].remove(at: i) }
    }

    /// Moves an item to `index` within its own shelf. `index` is the destination
    /// position in the array *after* removal (SwiftUI `onMove` semantics are
    /// handled by `move(fromOffsets:toOffset:)`).
    public mutating func move(id: UUID, to index: Int) throws {
        guard let (shelf, from) = layout.shelf(containing: id) else { throw DockEditError.itemNotFound }
        try commit { l in
            var items = l[shelf]
            let item = items.remove(at: from)
            guard (0...items.count).contains(index) else { throw DockEditError.indexOutOfRange }
            items.insert(item, at: index)
            l[shelf] = items
        }
    }

    /// SwiftUI `List.onMove` style move.
    public mutating func move(shelf: DockLayout.Shelf, fromOffsets source: IndexSet, toOffset destination: Int) {
        commit { l in
            var items = l[shelf]
            let moving = source.sorted().map { items[$0] }
            let before = source.filter { $0 < destination }.count
            for i in source.sorted(by: >) { items.remove(at: i) }
            items.insert(contentsOf: moving, at: max(0, min(items.count, destination - before)))
            l[shelf] = items
        }
    }

    public mutating func update(id: UUID, _ body: (inout DockItem) -> Void) throws {
        guard let (shelf, i) = layout.shelf(containing: id) else { throw DockEditError.itemNotFound }
        commit { l in
            var item = l[shelf][i]
            let originalShelf = Self.shelf(for: item.content)
            body(&item)
            item.id = l[shelf][i].id
            if Self.shelf(for: item.content) == originalShelf { l[shelf][i] = item }
        }
    }

    public mutating func setWidgetSize(id: UUID, _ size: WidgetSize) throws {
        try update(id: id) { item in
            if case .widget(var w) = item.content { w.size = size; item.content = .widget(w) }
        }
    }

    public mutating func setWidgetStyle(id: UUID, _ style: WidgetStyle) throws {
        try update(id: id) { item in
            if case .widget(var w) = item.content { w.style = style; item.content = .widget(w) }
        }
    }

    /// Sets (or, with nil, removes) one per-instance setting of a widget. A removed
    /// key falls back to the extension-wide setting (`WidgetContext.configuration(_:)`).
    public mutating func setWidgetConfiguration(id: UUID, key: String, value: JSONValue?) throws {
        try update(id: id) { item in
            if case .widget(var w) = item.content {
                WidgetConfigFields.setOverride(value, forKey: key, in: &w.configuration)
                item.content = .widget(w)
            }
        }
    }

    public mutating func setRowMode(_ mode: RowMode) { commit { $0.rowMode = mode } }

    /// Groups apps into a new folder at the position of the first one.
    public mutating func makeFolder(named name: String, from ids: [UUID]) throws {
        // Keep the dock's left-to-right order, not the selection order.
        let apps = layout.apps.filter { ids.contains($0.id) }.compactMap { $0.appReference }
        guard !apps.isEmpty else { throw DockEditError.itemNotFound }
        commit { l in
            let firstIndex = l.apps.firstIndex { ids.contains($0.id) } ?? l.apps.count
            let removedBefore = l.apps[..<firstIndex].filter { ids.contains($0.id) }.count
            l.apps.removeAll { ids.contains($0.id) }
            l.apps.insert(DockItem(content: .folder(AppFolder(name: name, apps: apps))), at: firstIndex - removedBefore)
        }
    }

    public mutating func replace(with newLayout: DockLayout) { commit { $0 = newLayout } }

    /// Enforces the invariants described on the type.
    public static func normalized(_ input: DockLayout) -> DockLayout {
        var l = input
        // Minimised-window cards are live state, never part of a layout.
        l.apps.removeAll { $0.content.isMinimizedWindow }
        l.widgets.removeAll { $0.content.isMinimizedWindow }
        // Widgets ↔ apps shelf hygiene.
        let strayWidgets = l.apps.filter { $0.content.isWidget }
        let strayApps = l.widgets.filter { !$0.content.isWidget && !$0.content.isDivider && !($0.content == .spacer) }
        l.apps.removeAll { $0.content.isWidget }
        l.widgets.removeAll { !$0.content.isWidget && !$0.content.isDivider && !($0.content == .spacer) }
        l.widgets.append(contentsOf: strayWidgets)
        l.apps.append(contentsOf: strayApps)

        // De-duplicate pinned apps (keep first).
        var seen = Set<String>()
        l.apps.removeAll { item in
            guard let key = item.appReference?.key else { return false }
            return !seen.insert(key).inserted
        }

        // Exactly one Trash, at the end.
        let hadTrash = l.apps.contains { $0.content.isTrash }
        let trash = l.apps.first { $0.content.isTrash }
        l.apps.removeAll { $0.content.isTrash }
        if hadTrash, let trash { l.apps.append(trash) }

        // Collapse dividers.
        func collapse(_ items: [DockItem]) -> [DockItem] {
            var out: [DockItem] = []
            for it in items {
                if it.content.isDivider {
                    if out.isEmpty || out.last!.content.isDivider { continue }
                }
                out.append(it)
            }
            // A divider immediately before Trash only is fine; trailing divider is not.
            while let last = out.last, last.content.isDivider { out.removeLast() }
            if out.count >= 2, out[out.count - 1].content.isTrash, out[out.count - 2].content.isDivider, out.count == 2 {
                out.remove(at: 0)
            }
            return out
        }
        l.apps = collapse(l.apps)
        l.widgets = collapse(l.widgets)
        return l
    }
}

/// Computes where a dragged item would land in a row.
public enum DropIndexCalculator {
    /// - Parameters:
    ///   - frames: (minX, width) of each item in the row, in order, excluding the dragged item.
    ///   - x: pointer x.
    /// - Returns: the insertion index in 0...frames.count.
    public static func insertionIndex(frames: [(minX: Double, width: Double)], pointerX x: Double) -> Int {
        for (i, f) in frames.enumerated() where x < f.minX + f.width / 2 { return i }
        return frames.count
    }

    /// Which item (if any) a file drop at x targets: an app icon accepts files
    /// when the pointer is over its middle 70 %, otherwise it is an insert.
    public enum FileDropTarget: Equatable { case onto(Int), insert(Int) }

    public static func fileDropTarget(frames: [(minX: Double, width: Double)], pointerX x: Double, acceptsFiles: (Int) -> Bool) -> FileDropTarget {
        for (i, f) in frames.enumerated() {
            let inset = f.width * 0.15
            if x >= f.minX + inset && x <= f.minX + f.width - inset && acceptsFiles(i) { return .onto(i) }
        }
        return .insert(insertionIndex(frames: frames, pointerX: x))
    }
}
