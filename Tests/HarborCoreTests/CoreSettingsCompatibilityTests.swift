import XCTest
@testable import HarborCore

/// Old (or hand-written, or newer) settings files must still load: every model
/// decodes missing keys with its memberwise defaults and ignores unknown keys.
final class CoreSettingsCompatibilityTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONFileSettingsStore.makeDecoder().decode(T.self, from: Data(json.utf8))
    }

    func testEmptyObjectsDecodeToDefaults() throws {
        XCTAssertEqual(try decode(DockAppearance.self, "{}"), DockAppearance())
        XCTAssertEqual(try decode(DockBehaviour.self, "{}"), DockBehaviour())
        // Saved layouts from before the smart dock decode with it on.
        XCTAssertEqual(try decode(DockLayout.self, "{}"), DockLayout(smartApps: true))
        XCTAssertEqual(try decode(ExtensionUserState.self, "{}"), ExtensionUserState())
        XCTAssertEqual(try decode(WidgetStyle.self, "{}"), WidgetStyle())
    }

    func testOldAppearanceWithoutNewFields() throws {
        // Shape written before followSystemAppearance, iconStyle, cornerStyle,
        // widgetRowHeight and increaseContrast existed.
        let a = try decode(DockAppearance.self, """
        {"material":"dark","tint":{"red":1,"green":0,"blue":0,"alpha":1},"glassOpacity":0.8,"iconSize":48,
         "magnification":"small","widgetTone":"automatic","runningIndicator":"line","showLabelsOnHover":false,
         "showBadges":true,"showDividers":false,"matchWallpaperTint":false,"reduceTransparency":false}
        """)
        XCTAssertEqual(a.material, .dark)
        XCTAssertEqual(a.iconSize, 48)
        XCTAssertEqual(a.runningIndicator, .line)
        XCTAssertFalse(a.followSystemAppearance)
        XCTAssertEqual(a.iconStyle, .standard)
        XCTAssertEqual(a.cornerStyle, .concentric)
        XCTAssertEqual(a.widgetRowHeight, 1.2)
        XCTAssertFalse(a.increaseContrast)
    }

    func testUnknownKeysAreIgnored() throws {
        let b = try decode(DockBehaviour.self, #"{"position":"left","someFutureSetting":42}"#)
        XCTAssertEqual(b.position, .left)
        XCTAssertTrue(b.minimizeIntoIcon)
    }

    func testMinimalSettingsFileGetsDefaultSpace() throws {
        let s = try decode(HarborSettings.self, #"{"schemaVersion":1}"#)
        XCTAssertEqual(s.spaces.count, 1)
        XCTAssertEqual(s.activeSpaceID, s.spaces[0].id)
        XCTAssertEqual(s.appearance, .default)
        XCTAssertEqual(s.behaviour, .default)
        XCTAssertFalse(s.hasCompletedOnboarding)
    }

    func testStaleActiveSpaceFallsBackToFirst() throws {
        let id = UUID()
        let s = try decode(HarborSettings.self, """
        {"spaces":[{"id":"\(id.uuidString)","name":"Work"}],"activeSpaceID":"\(UUID().uuidString)"}
        """)
        XCTAssertEqual(s.activeSpaceID, id)
        XCTAssertEqual(s.spaces[0].name, "Work")
        XCTAssertEqual(s.spaces[0].symbolName, "square.grid.2x2")
        XCTAssertEqual(s.spaces[0].layout, DockLayout())
    }

    func testMinimalItems() throws {
        let w = try decode(WidgetInstance.self, #"{"extensionID":"harbor.builtin","kind":"clock"}"#)
        XCTAssertEqual(w, WidgetInstance(extensionID: "harbor.builtin", kind: "clock"))
        let f = try decode(FileStack.self, #"{"path":"~/Downloads"}"#)
        XCTAssertEqual(f.name, "Downloads")
        XCTAssertEqual(f.sort, .dateAdded)
        XCTAssertEqual(f.maxItems, 20)
        let folder = try decode(AppFolder.self, #"{"name":"Dev"}"#)
        XCTAssertEqual(folder, AppFolder(name: "Dev"))
        XCTAssertThrowsError(try decode(WidgetInstance.self, #"{"kind":"clock"}"#))
    }

    func testRoundTripKeepsNewFields() throws {
        var s = HarborSettings.makeDefault()
        s.appearance.followSystemAppearance = true
        s.appearance.iconStyle = .tinted
        s.appearance.cornerStyle = .compact
        s.appearance.widgetRowHeight = 1.4
        s.appearance.increaseContrast = true
        s.behaviour.minimizeIntoIcon = false
        let data = try JSONFileSettingsStore.makeEncoder().encode(s)
        XCTAssertEqual(try JSONFileSettingsStore.makeDecoder().decode(HarborSettings.self, from: data), s)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains(#""iconStyle" : "tinted""#))
    }

    func testIconStyleRawValueIsDefault() throws {
        XCTAssertEqual(DockIconStyle.standard.rawValue, "default")
        XCTAssertEqual(try decode(DockAppearance.self, #"{"iconStyle":"default"}"#).iconStyle, .standard)
    }

    func testMigratorCopiesLegacyContrastFlag() throws {
        let json = #"{"schemaVersion":1,"appearance":{"reduceTransparency":true},"spaces":[{"name":"A","appearanceOverride":{"reduceTransparency":true}}]}"#
        let migrated = try SettingsMigrator.migrate(Data(json.utf8))
        let s = try JSONFileSettingsStore.makeDecoder().decode(HarborSettings.self, from: migrated)
        XCTAssertTrue(s.appearance.reduceTransparency)
        XCTAssertTrue(s.appearance.increaseContrast)
        XCTAssertEqual(s.spaces[0].appearanceOverride?.increaseContrast, true)
        // Files that already have the key keep it.
        let explicit = #"{"appearance":{"reduceTransparency":true,"increaseContrast":false},"spaces":[]}"#
        let s2 = try JSONFileSettingsStore.makeDecoder().decode(HarborSettings.self, from: SettingsMigrator.migrate(Data(explicit.utf8)))
        XCTAssertFalse(s2.appearance.increaseContrast)
    }

    func testFollowSystemAppearanceResolvesLightAndDarkOnly() {
        var a = DockAppearance(material: .light, followSystemAppearance: true)
        XCTAssertEqual(a.resolvedMaterial(systemIsDark: true), .dark)
        XCTAssertEqual(a.resolvedMaterial(systemIsDark: false), .light)
        a.material = .dark
        XCTAssertEqual(a.resolvedMaterial(systemIsDark: false), .light)
        a.material = .tinted
        XCTAssertEqual(a.resolvedMaterial(systemIsDark: true), .tinted)
        a.material = .light; a.followSystemAppearance = false
        XCTAssertEqual(a.resolved(systemIsDark: true).material, .light)
    }
}
