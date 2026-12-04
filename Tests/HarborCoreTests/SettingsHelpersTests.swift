import XCTest
@testable import HarborCore

final class SettingsHelpersTests: XCTestCase {
    // MARK: Search

    func testSearchFindsByTitleAndKeyword() {
        let index = SettingsSearchIndex()
        XCTAssertEqual(index.search("magnif").first?.entry.id, "appearance.magnification")
        XCTAssertEqual(index.search("autohide").first?.entry.pane, .behaviour)
        XCTAssertTrue(index.search("tint colour").contains { $0.entry.id == "appearance.tint" })
    }

    func testSearchRequiresEveryWord() {
        let index = SettingsSearchIndex()
        XCTAssertTrue(index.search("icon zebra").isEmpty)
        XCTAssertTrue(index.search("   ").isEmpty)
    }

    func testTitleMatchesRankAboveKeywordMatches() {
        let entries = [
            SettingsSearchEntry(id: "a", title: "Something else", pane: .layout, section: "X", keywords: ["dock"]),
            SettingsSearchEntry(id: "b", title: "Dock size", pane: .appearance, section: "Y"),
        ]
        XCTAssertEqual(SettingsSearchIndex(entries: entries).search("dock").map(\.entry.id), ["b", "a"])
    }

    func testMatchingPanesKeepsSidebarOrder() {
        let panes = SettingsSearchIndex().matchingPanes("display")
        XCTAssertEqual(panes, panes.sorted { SettingsPane.allCases.firstIndex(of: $0)! < SettingsPane.allCases.firstIndex(of: $1)! })
        XCTAssertTrue(panes.contains(.behaviour))
    }

    func testCatalogIDsAreUnique() {
        let ids = SettingsSearchIndex.catalog.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count)
    }

    // MARK: Spaces

    func testUniqueName() {
        XCTAssertEqual(SpaceHelpers.uniqueName("Work", existing: ["Home"]), "Work")
        XCTAssertEqual(SpaceHelpers.uniqueName("Work", existing: ["work", "Work 2"]), "Work 3")
        XCTAssertEqual(SpaceHelpers.uniqueName("  ", existing: []), "Space")
    }

    func testSuggestedSymbol() {
        XCTAssertEqual(SpaceHelpers.suggestedSymbol(for: "Deep Work"), "briefcase")
        XCTAssertEqual(SpaceHelpers.suggestedSymbol(for: "Music time"), "music.note")
        XCTAssertEqual(SpaceHelpers.suggestedSymbol(for: "Qwerty"), "square.grid.2x2")
    }

    func testSummary() {
        let space = PresetCatalog.everyday.makeSpace()
        XCTAssertEqual(SpaceHelpers.summary(of: space), "10 apps · 7 widgets · Two rows · Everyday preset")
        XCTAssertEqual(SpaceHelpers.previewApps(of: space).count, 5)
    }

    // MARK: Displays

    private func display(_ id: String, main: Bool) -> DisplayInfo {
        DisplayInfo(id: id, name: id, frame: .zero, visibleFrame: .zero, isMain: main)
    }

    func testDisplayRowsFallBackToActiveSpace() {
        var s = HarborSettings.makeDefault()
        let second = PresetCatalog.studio.makeSpace()
        s.spaces.append(second)
        s.displayAssignments = ["B": second.id, "C": UUID()]
        let rows = DisplayAssignmentResolver.rows(displays: [display("B", main: false), display("A", main: true), display("C", main: false)], settings: s)
        XCTAssertEqual(rows.map(\.display.id), ["A", "B", "C"])
        XCTAssertEqual(rows[0].spaceID, s.activeSpaceID)
        XCTAssertFalse(rows[0].isExplicit)
        XCTAssertEqual(rows[1].spaceID, second.id)
        XCTAssertTrue(rows[1].isExplicit)
        XCTAssertFalse(rows[2].isExplicit)
    }

    func testPruneKeepsDisconnectedButValidAssignments() {
        let s = HarborSettings.makeDefault()
        let pruned = DisplayAssignmentResolver.pruned(["gone-display": s.spaces[0].id, "x": UUID()], spaces: s.spaces)
        XCTAssertEqual(Array(pruned.keys), ["gone-display"])
    }

    func testEveryPermissionHasExplanation() {
        for p in SystemPermission.allCases {
            let info = PermissionExplainer.info(for: p)
            XCTAssertFalse(info.reason.isEmpty)
            XCTAssertTrue(info.settingsURL.hasPrefix("x-apple.systempreferences:"))
        }
        XCTAssertEqual(SystemPermission.allCases.filter { PermissionExplainer.info(for: $0).askedUpFront }, [.accessibility])
    }

    // MARK: System Dock import

    func testImportsPersistentApps() {
        let raw: [Any] = [
            ["tile-type": "file-tile", "tile-data": ["bundle-identifier": "com.apple.Safari", "file-label": "Safari",
                                                     "file-data": ["_CFURLString": "file:///Applications/Safari.app/"]]],
            ["tile-type": "file-tile", "tile-data": ["file-label": "",
                                                     "file-data": ["_CFURLString": "file:///Applications/My%20Tool.app/"]]],
            ["tile-type": "spacer-tile", "tile-data": [:]],
            ["tile-type": "file-tile", "tile-data": ["bundle-identifier": "com.apple.safari"]], // duplicate, case-insensitive
            "garbage",
        ]
        let apps = SystemDockImporter.apps(fromPersistentApps: raw)
        XCTAssertEqual(apps.count, 2)
        XCTAssertEqual(apps[0].bundleIdentifier, "com.apple.Safari")
        XCTAssertEqual(apps[1].path, "/Applications/My Tool.app")
        XCTAssertEqual(apps[1].displayName, "My Tool")
    }

    func testImportedAppsReplaceOnlyApps() {
        let layout = PresetCatalog.everyday.makeLayout()
        let new = SystemDockImporter.layout(layout, replacingAppsWith: [KnownApp.terminal, KnownApp.xcode])
        XCTAssertEqual(new.apps.compactMap(\.appReference), [KnownApp.terminal, KnownApp.xcode])
        XCTAssertTrue(new.apps.last?.content.isTrash ?? false)
        XCTAssertEqual(new.widgets, layout.widgets)
        XCTAssertEqual(SystemDockImporter.layout(layout, replacingAppsWith: []), layout)
    }

    // MARK: Drag payload

    func testWidgetDragPayloadRoundTrip() {
        let p = WidgetDragPayload(extensionID: "com.example.x", kind: "stars", size: .medium)
        XCTAssertEqual(WidgetDragPayload(string: p.stringValue), p)
        XCTAssertNil(WidgetDragPayload(string: "harbor-widget:a|b"))
        XCTAssertNil(WidgetDragPayload(string: "harbor-widget:a|b|XL"))
        XCTAssertNil(WidgetDragPayload(string: "hello"))
        XCTAssertEqual(p.makeItem().widget?.kind, "stars")
    }
}
