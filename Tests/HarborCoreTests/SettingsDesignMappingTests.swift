import XCTest
@testable import HarborCore

final class SettingsDesignMappingTests: XCTestCase {
    func testDockTintsFollowDesignOrderAndCoverAllSwatches() {
        XCTAssertEqual(SettingsSwatches.dockTints.count, 8)
        XCTAssertEqual(SettingsSwatches.dockTints.first, .systemBlue)
        XCTAssertEqual(SettingsSwatches.dockTints[1], .systemIndigo)
        XCTAssertEqual(Set(SettingsSwatches.dockTints), Set(RGBAColor.tintSwatches))
        XCTAssertEqual(SettingsSwatches.widgetAccents, [.systemBlue, .systemGreen, .systemOrange, .systemPink, .systemPurple])
    }

    func testMagnificationSliderRoundTrips() {
        for level in [MagnificationLevel.small, .medium, .large] {
            XCTAssertEqual(MagnificationControl.level(forAmount: MagnificationControl.amount(for: level)), level)
        }
        XCTAssertEqual(MagnificationControl.level(forAmount: 0.1), .small)
        XCTAssertEqual(MagnificationControl.level(forAmount: 0.6), .medium)
        XCTAssertEqual(MagnificationControl.level(forAmount: 0.9), .large)
        XCTAssertFalse(MagnificationControl.isOn(.off))
        XCTAssertTrue(MagnificationControl.isOn(.small))
    }

    func testMagnificationToggle() {
        XCTAssertEqual(MagnificationControl.toggled(false, current: .large), .off)
        XCTAssertEqual(MagnificationControl.toggled(true, current: .off), .medium)
        XCTAssertEqual(MagnificationControl.toggled(true, current: .large), .large)
    }

    func testIndicatorToggleKeepsStyle() {
        XCTAssertEqual(IndicatorControl.toggled(false, current: .glow), RunningIndicatorStyle.none)
        XCTAssertEqual(IndicatorControl.toggled(true, current: .none), .dot)
        XCTAssertEqual(IndicatorControl.toggled(true, current: .line), .line)
        XCTAssertFalse(IndicatorControl.isShown(.none))
        XCTAssertFalse(IndicatorControl.visibleStyles.contains(.none))
    }

    func testWidgetMaterialMatchPinsResolvedTone() {
        XCTAssertTrue(WidgetMaterialMatch.matchesDock(.automatic))
        XCTAssertEqual(WidgetMaterialMatch.tone(matching: true, current: .dark, material: .light), .automatic)
        XCTAssertEqual(WidgetMaterialMatch.tone(matching: false, current: .automatic, material: .dark), .dark)
        XCTAssertEqual(WidgetMaterialMatch.tone(matching: false, current: .automatic, material: .tinted), .glass)
        XCTAssertEqual(WidgetMaterialMatch.tone(matching: false, current: .colorful, material: .light), .colorful)
    }

    func testOnboardingPermissionsMatchDesign() {
        XCTAssertEqual(OnboardingPermissions.list, [.accessibility, .automationMusic, .location, .calendar])
        XCTAssertEqual(OnboardingPermissions.list.filter { PermissionExplainer.info(for: $0).askedUpFront }, [.accessibility])
        XCTAssertEqual(OnboardingPermissions.title(for: .automationMusic), "Music and Spotify")
        XCTAssertTrue(OnboardingPermissions.note(for: .accessibility).hasPrefix("Needed now"))
        for p in SystemPermission.allCases { XCTAssertFalse(OnboardingPermissions.note(for: p).isEmpty) }
    }

    func testChipPaletteIsStable() {
        let a = WidgetChipPalette.color(extensionID: "com.example.x", kind: "w")
        XCTAssertEqual(a, WidgetChipPalette.color(extensionID: "com.example.x", kind: "w"))
        XCTAssertTrue(SettingsSwatches.dockTints.contains(a))
        XCTAssertEqual(WidgetChipPalette.color(extensionID: BuiltinWidget.extensionID, kind: BuiltinWidget.nowPlaying.kind), .systemPink)
    }

    func testEditModeCopy() {
        XCTAssertEqual(EditModeCopy.title(spaceName: "Home"), "Editing dock · Home space")
        XCTAssertEqual(EditModeCopy.title(spaceName: "Work Space"), "Editing dock · Work Space")
        XCTAssertEqual(EditModeCopy.dragHint(rowMode: .two), "or drag the preview into either row")
        XCTAssertEqual(EditModeCopy.dragHint(rowMode: .one), "or drag the preview into the dock")
    }

    func testWidgetRowHeightControl() {
        XCTAssertEqual(WidgetRowHeightControl.label(1.2), "1.2 × icon size")
        XCTAssertEqual(WidgetRowHeightControl.label(1.0), "1 × icon size")
        XCTAssertEqual(WidgetRowHeightControl.nearestOption(1.23), 1.2)
        XCTAssertTrue(WidgetRowHeightControl.options.contains(DockAppearance.defaultWidgetRowHeight))
    }

    func testFollowSystemAppearanceCopy() {
        XCTAssertNil(FollowSystemAppearanceCopy.note(followSystem: true, material: .light))
        XCTAssertNil(FollowSystemAppearanceCopy.note(followSystem: false, material: .tinted))
        XCTAssertNotNil(FollowSystemAppearanceCopy.note(followSystem: true, material: .clear))
    }

    func testSearchFindsNewSettings() {
        let index = SettingsSearchIndex()
        XCTAssertEqual(index.search("dark mode").first?.entry.id, "appearance.followSystem")
        XCTAssertEqual(index.search("icon style").first?.entry.id, "appearance.iconStyle")
        XCTAssertEqual(index.search("widget row height").first?.entry.id, "layout.widgetRowHeight")
        XCTAssertEqual(index.search("minimise").first?.entry.id, "behaviour.minimize")
        XCTAssertEqual(index.search("increase contrast").first?.entry.id, "a11y.contrast")
    }

    func testSidebarOrderMatchesDesign() {
        XCTAssertEqual(Array(SettingsPane.allCases.prefix(5)), [.appearance, .layout, .behaviour, .spaces, .extensions])
    }

    func testSearchFindsMovedSettingsInLayout() {
        let index = SettingsSearchIndex()
        XCTAssertEqual(index.search("magnification").first?.entry.pane, .layout)
        XCTAssertEqual(index.search("icon size").first?.entry.pane, .layout)
        XCTAssertEqual(index.search("reduce transparency").first?.entry.pane, .accessibility)
    }
}
