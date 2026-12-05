import XCTest
@testable import HarborCore

final class CoreLayoutEngineTests: XCTestCase {
    private let engine = DockLayoutEngine()

    private func layout(_ mode: RowMode = .two) -> DockLayout {
        DockLayout(rowMode: mode,
                   apps: [.app("com.apple.finder", "Finder"), .app("com.apple.Safari", "Safari"), .divider,
                          DockItem(content: .stack(.downloads)), .trash],
                   widgets: [BuiltinWidget.analogClock.makeItem(), BuiltinWidget.nowPlaying.makeItem()])
    }

    private func app(_ pid: Int32, _ bundle: String, active: Bool = false, launched: TimeInterval = 0, finished: Bool = true) -> RunningAppInfo {
        RunningAppInfo(processID: pid, bundleIdentifier: bundle, name: bundle, isActive: active,
                       launchDate: Date(timeIntervalSince1970: launched), isFinishedLaunching: finished)
    }

    func testTwoRowsPutsWidgetsBelowApps() {
        let rows = engine.rows(for: layout(), running: [])
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0].count, 5)
        XCTAssertTrue(rows[1].allSatisfy { $0.item.content.isWidget })
    }

    func testOneRowMergesWidgetsDividerApps() {
        let rows = engine.rows(for: layout(.one), running: [])
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].count, 2 + 1 + 5)
        XCTAssertTrue(rows[0][2].item.content.isDivider)
        XCTAssertTrue(rows[0][0].item.content.isWidget)
    }

    func testOneRowWithoutWidgetsHasNoExtraDivider() {
        var l = layout(.one); l.widgets = []
        let rows = engine.rows(for: l, running: [])
        XCTAssertEqual(rows, [rows[0]])
        XCTAssertEqual(rows[0].count, 5)
    }

    func testTwoRowsWithoutWidgetsIsSingleRow() {
        var l = layout(); l.widgets = []
        XCTAssertEqual(engine.rows(for: l, running: []).count, 1)
    }

    func testHideWidgets() {
        XCTAssertEqual(engine.rows(for: layout(), running: [], showWidgets: false).count, 1)
    }

    func testRunningDecoration() {
        let rows = engine.rows(for: layout(), running: [app(10, "com.apple.Safari", active: true)],
                               badges: ["com.apple.Safari": "3"], attention: ["com.apple.Safari"], progress: ["com.apple.Safari": 0.5])
        let safari = rows[0][1]
        XCTAssertTrue(safari.decoration.isRunning)
        XCTAssertTrue(safari.decoration.isActive)
        XCTAssertEqual(safari.decoration.badge, "3")
        XCTAssertTrue(safari.decoration.needsAttention)
        XCTAssertEqual(safari.decoration.progress, 0.5)
        XCTAssertFalse(rows[0][0].decoration.isRunning)
    }

    func testTransientAppsInsertedBeforeTailSortedByLaunch() {
        let running = [app(30, "com.late.app", launched: 200), app(20, "com.early.app", launched: 100), app(1, "com.apple.finder")]
        let row = engine.rows(for: layout(), running: running)[0]
        let names = row.map { $0.item.displayName }
        XCTAssertEqual(names, ["Finder", "Safari", "com.early.app", "com.late.app", "Divider", "Downloads", "Trash"])
        XCTAssertTrue(row[2].isTransient)
        XCTAssertFalse(row[2].item.isPinned)
        XCTAssertFalse(row[0].isTransient)
    }

    func testTransientIDsAreStable() {
        let a = app(30, "com.x")
        XCTAssertEqual(DockLayoutEngine.transientID(for: a), DockLayoutEngine.transientID(for: app(99, "com.x")))
        XCTAssertNotEqual(DockLayoutEngine.transientID(for: a), DockLayoutEngine.transientID(for: app(30, "com.y")))
    }

    func testShowRunningAppsOff() {
        var l = layout(); l.showRunningApps = false
        let row = engine.rows(for: l, running: [app(5, "com.other")])[0]
        XCTAssertEqual(row.count, 5)
    }

    func testTransientAppendedWhenNoTail() {
        let l = DockLayout(apps: [.app("com.apple.finder", "Finder")])
        let row = engine.rows(for: l, running: [app(5, "com.other")])[0]
        XCTAssertEqual(row.map(\.item.displayName), ["Finder", "com.other", "Trash"], "Trash always ends the dock")
    }

    func testAppsInFolderAreNotTransientAndFolderShowsRunning() {
        var l = layout()
        l.apps.insert(DockItem(content: .folder(AppFolder(name: "Dev", apps: [AppReference(bundleIdentifier: "com.dev", displayName: "Dev")]))), at: 0)
        let row = engine.rows(for: l, running: [app(5, "com.dev")])[0]
        XCTAssertFalse(row.contains { $0.isTransient })
        XCTAssertTrue(row[0].decoration.isRunning)
    }

    func testLaunchingDecoration() {
        let row = engine.rows(for: layout(), running: [app(5, "com.apple.finder", finished: false)])[0]
        XCTAssertTrue(row[0].decoration.isLaunching)
    }

    func testDeterministicUUIDIsStableAndVersioned() {
        let a = UUID.deterministic(from: "hello"), b = UUID.deterministic(from: "hello")
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, UUID.deterministic(from: "hello!"))
        XCTAssertEqual(a.uuidString[a.uuidString.index(a.uuidString.startIndex, offsetBy: 14)], "5")
    }
}
