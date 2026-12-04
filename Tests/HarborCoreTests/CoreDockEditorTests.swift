import XCTest
@testable import HarborCore

final class CoreDockEditorTests: XCTestCase {
    private func makeEditor() -> DockEditor {
        DockEditor(layout: DockLayout(apps: [.app("a", "A"), .app("b", "B"), .divider, DockItem(content: .stack(.downloads)), .trash],
                                      widgets: [BuiltinWidget.analogClock.makeItem()]))
    }

    private func names(_ items: [DockItem]) -> [String] { items.map(\.displayName) }

    func testInsertAppGoesBeforeDivider() throws {
        var e = makeEditor()
        try e.insert(.app("c", "C"))
        XCTAssertEqual(names(e.layout.apps), ["A", "B", "C", "Divider", "Downloads", "Trash"])
    }

    func testInsertWidgetGoesToWidgetShelf() throws {
        var e = makeEditor()
        try e.insert(BuiltinWidget.weather.makeItem())
        XCTAssertEqual(e.layout.widgets.count, 2)
        XCTAssertEqual(e.layout.apps.count, 5)
    }

    func testInsertAtIndexAndOutOfRange() throws {
        var e = makeEditor()
        try e.insert(.app("c", "C"), at: 0)
        XCTAssertEqual(e.layout.apps.first?.displayName, "C")
        XCTAssertThrowsError(try e.insert(.app("d", "D"), at: 99)) { XCTAssertEqual($0 as? DockEditError, .indexOutOfRange) }
    }

    func testDuplicateAppRejected() {
        var e = makeEditor()
        XCTAssertThrowsError(try e.insert(.app("a", "A again"))) { XCTAssertEqual($0 as? DockEditError, .duplicateApp("A again")) }
    }

    func testSecondTrashIgnored() throws {
        var e = makeEditor()
        try e.insert(.trash)
        XCTAssertEqual(e.layout.apps.filter { $0.content.isTrash }.count, 1)
        XCTAssertFalse(e.canUndo)
    }

    func testTrashNotRemovable() {
        var e = makeEditor()
        let trash = e.layout.apps.last!
        XCTAssertThrowsError(try e.remove(id: trash.id)) { XCTAssertEqual($0 as? DockEditError, .notRemovable) }
        XCTAssertThrowsError(try e.remove(id: UUID())) { XCTAssertEqual($0 as? DockEditError, .itemNotFound) }
    }

    func testRemoveCollapsesDividers() throws {
        var e = DockEditor(layout: DockLayout(apps: [.app("a", "A"), .divider, .app("b", "B"), .divider, .trash]))
        try e.remove(id: e.layout.apps[2].id)
        XCTAssertEqual(names(e.layout.apps), ["A", "Divider", "Trash"])
    }

    func testTrashAlwaysLast() throws {
        var e = makeEditor()
        let trash = e.layout.apps.last!
        try e.move(id: trash.id, to: 0)
        XCTAssertTrue(e.layout.apps.last!.content.isTrash)
    }

    func testNormalizationMovesStrayItems() {
        let l = DockLayout(apps: [BuiltinWidget.weather.makeItem(), .app("a", "A")], widgets: [.app("b", "B")])
        let n = DockEditor.normalized(l)
        XCTAssertEqual(names(n.apps), ["A", "B"])
        XCTAssertEqual(n.widgets.count, 1)
        XCTAssertTrue(n.widgets[0].content.isWidget)
    }

    func testNormalizationDedupesAndStripsEdgeDividers() {
        let l = DockLayout(apps: [.divider, .app("a", "A"), .app("a", "A2"), .divider, .divider, .app("b", "B"), .divider])
        XCTAssertEqual(names(DockEditor.normalized(l).apps), ["A", "Divider", "B"])
    }

    func testMoveAndUndoRedo() throws {
        var e = makeEditor()
        let b = e.layout.apps[1]
        try e.move(id: b.id, to: 0)
        XCTAssertEqual(names(e.layout.apps).prefix(2), ["B", "A"])
        XCTAssertTrue(e.canUndo)
        e.undo()
        XCTAssertEqual(names(e.layout.apps).prefix(2), ["A", "B"])
        XCTAssertTrue(e.canRedo)
        e.redo()
        XCTAssertEqual(names(e.layout.apps).prefix(2), ["B", "A"])
        try e.insert(.app("c", "C"))
        XCTAssertFalse(e.canRedo, "a new edit clears redo")
    }

    func testNoOpEditDoesNotPushHistory() throws {
        var e = makeEditor()
        try e.move(id: e.layout.apps[0].id, to: 0)
        XCTAssertFalse(e.canUndo)
    }

    func testHistoryLimit() throws {
        var e = makeEditor()
        e.historyLimit = 3
        for i in 0..<6 { try e.insert(.app("x\(i)", "X\(i)")) }
        var undos = 0
        while e.canUndo { e.undo(); undos += 1 }
        XCTAssertEqual(undos, 3)
    }

    func testOnMoveSemantics() {
        var e = DockEditor(layout: DockLayout(apps: [.app("a", "A"), .app("b", "B"), .app("c", "C")]))
        e.move(shelf: .apps, fromOffsets: IndexSet(integer: 0), toOffset: 3)
        XCTAssertEqual(names(e.layout.apps), ["B", "C", "A"])
        e.move(shelf: .apps, fromOffsets: IndexSet([1, 2]), toOffset: 0)
        XCTAssertEqual(names(e.layout.apps), ["C", "A", "B"])
    }

    func testWidgetSizeAndStyle() throws {
        var e = makeEditor()
        let id = e.layout.widgets[0].id
        try e.setWidgetSize(id: id, .large)
        try e.setWidgetStyle(id: id, WidgetStyle(tone: .dark, variant: "digital"))
        let w = e.layout.widgets[0].widget!
        XCTAssertEqual(w.size, .large)
        XCTAssertEqual(w.style.tone, .dark)
        XCTAssertEqual(w.style.variant, "digital")
        XCTAssertEqual(e.layout.widgets[0].id, id)
    }

    func testUpdateCannotChangeShelfOrID() throws {
        var e = makeEditor()
        let a = e.layout.apps[0]
        try e.update(id: a.id) { $0.content = BuiltinWidget.weather.makeItem().content; $0.id = UUID() }
        XCTAssertEqual(e.layout.apps[0], a)
    }

    func testMakeFolder() throws {
        var e = DockEditor(layout: DockLayout(apps: [.app("x", "X"), .app("a", "A"), .app("b", "B"), .trash]))
        try e.makeFolder(named: "Dev", from: [e.layout.apps[2].id, e.layout.apps[1].id])
        XCTAssertEqual(names(e.layout.apps), ["X", "Dev", "Trash"])
        guard case .folder(let f) = e.layout.apps[1].content else { return XCTFail("expected folder") }
        XCTAssertEqual(f.apps.map(\.displayName), ["A", "B"])
        XCTAssertThrowsError(try e.makeFolder(named: "Empty", from: [UUID()]))
    }

    func testSetRowModeAndReplace() {
        var e = makeEditor()
        e.setRowMode(.one)
        XCTAssertEqual(e.layout.rowMode, .one)
        e.replace(with: PresetCatalog.minimal.makeLayout())
        XCTAssertEqual(e.layout.rowMode, .one)
        e.undo()
        XCTAssertEqual(e.layout.apps.count, 5)
    }

    func testDropIndex() {
        let frames: [(minX: Double, width: Double)] = [(0, 60), (70, 60), (140, 60)]
        XCTAssertEqual(DropIndexCalculator.insertionIndex(frames: frames, pointerX: -5), 0)
        XCTAssertEqual(DropIndexCalculator.insertionIndex(frames: frames, pointerX: 31), 1)
        XCTAssertEqual(DropIndexCalculator.insertionIndex(frames: frames, pointerX: 99), 1)
        XCTAssertEqual(DropIndexCalculator.insertionIndex(frames: frames, pointerX: 101), 2)
        XCTAssertEqual(DropIndexCalculator.insertionIndex(frames: frames, pointerX: 500), 3)
        XCTAssertEqual(DropIndexCalculator.insertionIndex(frames: [], pointerX: 10), 0)
    }

    func testFileDropTarget() {
        let frames: [(minX: Double, width: Double)] = [(0, 60), (70, 60)]
        XCTAssertEqual(DropIndexCalculator.fileDropTarget(frames: frames, pointerX: 30, acceptsFiles: { _ in true }), .onto(0))
        XCTAssertEqual(DropIndexCalculator.fileDropTarget(frames: frames, pointerX: 2, acceptsFiles: { _ in true }), .insert(0))
        XCTAssertEqual(DropIndexCalculator.fileDropTarget(frames: frames, pointerX: 95, acceptsFiles: { $0 == 0 }), .insert(1))
    }
}
