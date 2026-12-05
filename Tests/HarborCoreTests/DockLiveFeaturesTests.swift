import XCTest
@testable import HarborCore

final class AppStatusTests: XCTestCase {
    func testSanitisesWhitespaceAndCapsLength() {
        XCTAssertEqual(AppStatus(text: "  Exporting\n ·  42 %  ").text, "Exporting · 42 %")
        let long = AppStatus(text: String(repeating: "a", count: 40)).text
        XCTAssertEqual(long.count, AppStatus.maxLength)
        XCTAssertTrue(long.hasSuffix("…"))
        XCTAssertEqual(AppStatus(text: "", symbolName: "  ").symbolName, nil)
    }

    func testChipVersusPill() {
        XCTAssertTrue(AppStatus(text: "", tone: .success, symbolName: "checkmark").isChip)
        XCTAssertFalse(AppStatus(text: "12:04", symbolName: "phone.fill").isChip)
        XCTAssertTrue(AppStatus(text: " ").isEmpty)
    }

    func testParseLooseValues() {
        XCTAssertEqual(AppStatus.parse(.string("Build")), AppStatus(text: "Build"))
        XCTAssertNil(AppStatus.parse(.null))
        XCTAssertNil(AppStatus.parse(.string("   ")))
        let parsed = AppStatus.parse(.object(["text": .string("Failed"), "tone": .string("critical"), "symbol": .string("xmark")]))
        XCTAssertEqual(parsed, AppStatus(text: "Failed", tone: .critical, symbolName: "xmark"))
        XCTAssertEqual(AppStatus.parse(.object(["text": .string("x"), "tone": .string("bogus")]))?.tone, .neutral)
    }

    func testDecodingIsTolerant() throws {
        let s = try JSONDecoder().decode(AppStatus.self, from: Data(#"{"text":"Live","tone":"weird"}"#.utf8))
        XCTAssertEqual(s, AppStatus(text: "Live"))
    }

    func testLayoutEngineDecoratesStatusByBundleID() {
        let layout = DockLayout(apps: [.app("com.apple.FinalCut", "Final Cut"), .app("com.apple.Music", "Music")])
        let status = AppStatus(text: "Exporting · 42 %", tone: .accent)
        let rows = DockLayoutEngine().rows(for: layout, running: [], statuses: ["com.apple.FinalCut": status, "com.apple.Music": AppStatus(text: "")])
        // rows[0][0] is Finder, which always leads the dock.
        XCTAssertEqual(rows[0][1].decoration.status, status)
        XCTAssertNil(rows[0][2].decoration.status, "empty statuses are dropped")
    }

    func testPillMetricsScaleFromCanvas() {
        let m = DockStatusPillMetrics(iconSize: 56)
        XCTAssertEqual(m.height, 24); XCTAssertEqual(m.fontSize, 12); XCTAssertEqual(m.horizontalPadding, 10); XCTAssertEqual(m.gap, 6)
        XCTAssertEqual(DockStatusPillMetrics(iconSize: 24).height, 14)
    }
}

final class MinimizedWindowShelfTests: XCTestCase {
    let app = RunningAppInfo(processID: 10, bundleIdentifier: "com.apple.Safari", name: "Safari")
    let notes = RunningAppInfo(processID: 20, bundleIdentifier: "com.apple.Notes", name: "Notes")

    func ref(_ id: UInt32, pid: Int32 = 10, title: String = "W") -> MinimizedWindowReference {
        MinimizedWindowReference(windowID: id, processID: pid, title: title, app: AppReference(bundleIdentifier: "x", displayName: "X"))
    }

    func testReferencesKeepOnlyMinimised() {
        let windows: [Int32: [WindowInfo]] = [
            10: [WindowInfo(windowID: 1, processID: 10, title: "A", frame: .zero, isMinimized: true),
                 WindowInfo(windowID: 2, processID: 10, title: "B", frame: .zero)],
            20: [WindowInfo(windowID: 3, processID: 20, title: "C", frame: .zero, isMinimized: true)]]
        let refs = MinimizedWindowShelf.references(apps: [app, notes]) { windows[$0] ?? [] }
        XCTAssertEqual(refs.map(\.windowID), [1, 3])
        XCTAssertEqual(refs.first?.app.bundleIdentifier, "com.apple.Safari")
        XCTAssertTrue(refs[0].window.isMinimized)
    }

    func testMergeKeepsOrderAppendsNewAndDropsRestored() {
        let merged = MinimizedWindowShelf.merge(previous: [ref(1), ref(2), ref(3)], current: [ref(4), ref(3, title: "New"), ref(1)])
        XCTAssertEqual(merged.map(\.windowID), [1, 3, 4])
        XCTAssertEqual(merged[1].title, "New")
    }

    func testMergeDistinguishesProcessesAndCaps() {
        let merged = MinimizedWindowShelf.merge(previous: [], current: [ref(1, pid: 1), ref(1, pid: 2)])
        XCTAssertEqual(merged.count, 2)
        let many = (1...12).map { ref(UInt32($0)) }
        XCTAssertEqual(MinimizedWindowShelf.merge(previous: [], current: many, limit: 8).map(\.windowID), Array(5...12).map(UInt32.init))
    }

    func testEnabledOnlyWhenNotMinimisingIntoIcon() {
        XCTAssertFalse(MinimizedWindowShelf.isEnabled(DockBehaviour()))
        XCTAssertTrue(MinimizedWindowShelf.isEnabled(DockBehaviour(minimizeIntoIcon: false)))
    }

    func testLayoutPutsCardsBeforeTrashAfterExistingDivider() {
        let layout = DockLayout(apps: [.app("a", "A"), .divider, .trash], showRunningApps: false)
        let rows = DockLayoutEngine().rows(for: layout, running: [], minimizedWindows: [ref(1), ref(2)])
        let kinds = rows[0].map { e -> String in
            switch e.item.content {
            case .app: return "app"; case .divider: return "div"; case .trash: return "trash"
            case .minimizedWindow: return "win"; default: return "?"
            }
        }
        // Finder always leads the dock.
        XCTAssertEqual(kinds, ["app", "app", "div", "win", "win", "trash"])
        XCTAssertTrue(rows[0][3].isTransient)
        XCTAssertEqual(rows[0][3].id, ref(1).entryID)
    }

    func testLayoutAddsDividerWhenNoneAndNoTrash() {
        // A layout without Trash still gets one (it always ends the dock); the
        // cards go before it, after a divider. Finder leads.
        let layout = DockLayout(apps: [.app("a", "A")], showRunningApps: false)
        let rows = DockLayoutEngine().rows(for: layout, running: [], minimizedWindows: [ref(1)])
        XCTAssertEqual(rows[0].count, 5)
        XCTAssertTrue(rows[0][2].item.content.isDivider)
        XCTAssertTrue(rows[0][2].isTransient)
        XCTAssertTrue(rows[0][3].item.content.isMinimizedWindow)
        XCTAssertTrue(rows[0][4].item.content.isTrash)
    }

    func testEditorNeverStoresCards() throws {
        var editor = DockEditor(layout: DockLayout(apps: [.app("a", "A"), DockItem(content: .minimizedWindow(ref(1))), .trash]))
        XCTAssertFalse(editor.layout.apps.contains { $0.content.isMinimizedWindow })
        XCTAssertThrowsError(try editor.insert(DockItem(content: .minimizedWindow(ref(2)))))
        XCTAssertFalse(DockItemContent.minimizedWindow(ref(1)).isRemovable)
    }

    func testMonitorPublishesChanges() {
        let fake = FakeWindowService(windows: [10: [WindowInfo(windowID: 7, processID: 10, title: "Doc", frame: .zero, isMinimized: true)]])
        let monitor = MinimizedWindowsMonitor(provider: fake)
        var received: [[UInt32]] = []
        let sub = monitor.subscribe { received.append($0.map(\.windowID)) }
        monitor.setApps([app])
        monitor.refresh()
        monitor.refresh() // unchanged: no new publish
        fake.windowsByPID[10] = []
        monitor.refresh()
        XCTAssertEqual(received, [[], [7], []])
        sub.cancel()
    }
}

final class GlobalHotKeyTests: XCTestCase {
    func testDefaultCombosAndDisplay() {
        let dock = HarborHotKeyAction.toggleDock.defaultCombo
        XCTAssertEqual(dock.displayString, "⌥⌘D")
        XCTAssertEqual(dock.keyCode, 2)
        XCTAssertEqual(dock.carbonModifiers, 0x0100 | 0x0800)
        let edit = HarborHotKeyAction.toggleEditMode.defaultCombo
        XCTAssertEqual(edit.displayString, "⌥⇧⌘D")
        XCTAssertEqual(edit.carbonModifiers, 0x0100 | 0x0200 | 0x0800)
        XCTAssertEqual(HotKeyCombo(keyCode: 1, modifiers: [.command, .control], keyLabel: "S").displayString, "⌃⌘S")
        let focus = HarborHotKeyAction.focusDock.defaultCombo
        XCTAssertEqual(focus.displayString, "⌃F3")
        XCTAssertEqual(focus.keyCode, 0x63)
        XCTAssertEqual(focus.carbonModifiers, 0x1000)
    }

    func testRegistrationsFollowSetting() {
        XCTAssertEqual(HarborHotKeyAction.registrations(for: DockBehaviour()).map(\.action), [.toggleDock, .toggleEditMode, .focusDock])
        XCTAssertTrue(HarborHotKeyAction.registrations(for: DockBehaviour(globalHotKeys: false)).isEmpty)
    }

    func testBehaviourDecodesWithoutHotKeyKey() throws {
        let b = try JSONDecoder().decode(DockBehaviour.self, from: Data("{}".utf8))
        XCTAssertTrue(b.globalHotKeys)
        let off = try JSONDecoder().decode(DockBehaviour.self, from: JSONEncoder().encode(DockBehaviour(globalHotKeys: false)))
        XCTAssertFalse(off.globalHotKeys)
    }

    func testFakeServiceRejectsDuplicates() throws {
        let service = FakeHotKeyService()
        var pressed = 0
        let combo = HarborHotKeyAction.toggleDock.defaultCombo
        let sub = try service.register(combo) { pressed += 1 }
        XCTAssertThrowsError(try service.register(combo) {})
        service.press(combo)
        sub.cancel()
        service.press(combo)
        XCTAssertEqual(pressed, 1)
    }
}

final class NewWindowMenuTests: XCTestCase {
    func testPrefersNewWindowTitleInFileMenu() {
        let items = [
            MenuItemFacts(title: "New Tab", commandCharacter: "T", menuTitle: "File"),
            MenuItemFacts(title: "New Window", commandCharacter: "N", menuTitle: "File"),
            MenuItemFacts(title: "New Private Window", commandCharacter: "N", commandModifiers: 1, menuTitle: "File"),
        ]
        XCTAssertEqual(NewWindowMenu.bestItem(items)?.title, "New Window")
    }

    func testFallsBackToCommandNAndSkipsDisabled() {
        let items = [
            MenuItemFacts(title: "New Window", isEnabled: false, menuTitle: "File"),
            MenuItemFacts(title: "Notes", commandCharacter: "N", commandModifiers: 2, menuTitle: "View"),
            MenuItemFacts(title: "New Note", commandCharacter: "n", menuTitle: "File"),
        ]
        XCTAssertEqual(NewWindowMenu.bestItem(items)?.title, "New Note")
        XCTAssertNil(NewWindowMenu.bestItem([MenuItemFacts(title: "Open…", commandCharacter: "O", menuTitle: "File")]))
    }

    func testFinderAndShellSpellings() {
        XCTAssertEqual(NewWindowMenu.bestItem([MenuItemFacts(title: "New Finder Window", commandCharacter: "N", menuTitle: "File")])?.title, "New Finder Window")
        let terminal = [MenuItemFacts(title: "New Window", menuTitle: "Shell"), MenuItemFacts(title: "New Window", menuTitle: "Window")]
        XCTAssertEqual(NewWindowMenu.bestItem(terminal)?.menuTitle, "Shell")
    }
}
