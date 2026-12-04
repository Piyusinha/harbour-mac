import XCTest
@testable import HarborCore

final class CoreSettingsTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("harbor-tests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private var store: JSONFileSettingsStore {
        JSONFileSettingsStore(fileURL: dir.appendingPathComponent("settings.json"), logger: MemoryLogger())
    }

    func testMissingFileLoadsDefaults() throws {
        let s = try store.load()
        XCTAssertEqual(s.spaces.count, 1)
        XCTAssertEqual(s.spaces[0].presetID, "everyday")
        XCTAssertEqual(s.schemaVersion, HarborSettings.currentSchemaVersion)
    }

    func testSaveLoadRoundTrip() throws {
        var s = HarborSettings.makeDefault()
        s.appearance.material = .tinted
        s.appearance.tint = .systemPink
        s.behaviour.position = .left
        s.extensions["com.a.b"] = ExtensionUserState(isEnabled: false, grantedPermissions: ["calendar"], settings: ["k": 1])
        s.spaces.append(PresetCatalog.developer.makeSpace())
        s.displayAssignments["DISPLAY-1"] = s.spaces[1].id
        try store.save(s)
        XCTAssertEqual(try store.load(), s)
    }

    func testSaveCreatesBackupAndCorruptFallsBack() throws {
        let st = store
        var s = HarborSettings.makeDefault()
        try st.save(s)
        s.appearance.iconSize = 77
        try st.save(s)
        XCTAssertTrue(FileManager.default.fileExists(atPath: st.backupURL.path))
        try Data("{not json".utf8).write(to: st.fileURL)
        let loaded = try st.load()
        XCTAssertEqual(loaded.appearance.iconSize, DockAppearance.default.iconSize, "backup holds the previous save")
    }

    func testCorruptWithoutBackupThrows() throws {
        let st = store
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("garbage".utf8).write(to: st.fileURL)
        XCTAssertThrowsError(try st.load()) { error in
            guard case SettingsStoreError.corrupt = error else { return XCTFail("\(error)") }
        }
    }

    func testFutureSchemaRejected() throws {
        let st = store
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(#"{"schemaVersion": 999}"#.utf8).write(to: st.fileURL)
        XCTAssertThrowsError(try st.load()) { XCTAssertEqual($0 as? SettingsStoreError, .unsupportedSchema(999)) }
    }

    func testMigrationFromV0AddsSchemaVersion() throws {
        var obj = try JSONSerialization.jsonObject(with: JSONFileSettingsStore.makeEncoder().encode(HarborSettings.makeDefault())) as! [String: Any]
        obj["schemaVersion"] = nil
        let migrated = try SettingsMigrator.migrate(JSONSerialization.data(withJSONObject: obj))
        let decoded = try JSONFileSettingsStore.makeDecoder().decode(HarborSettings.self, from: migrated)
        XCTAssertEqual(decoded.schemaVersion, HarborSettings.currentSchemaVersion)
        XCTAssertThrowsError(try SettingsMigrator.migrate(Data("[1]".utf8)))
    }

    func testInMemoryStore() throws {
        let m = InMemorySettingsStore()
        XCTAssertEqual(try m.load().spaces.count, 1)
        var s = try m.load(); s.developerMode = true
        try m.save(s)
        XCTAssertTrue(try m.load().developerMode)
        XCTAssertEqual(m.saveCount, 1)
    }

    // MARK: HarborSettings behaviour

    func testActiveSpaceAndPerDisplay() {
        let a = PresetCatalog.everyday.makeSpace(), b = PresetCatalog.developer.makeSpace()
        var s = HarborSettings(spaces: [a, b], displayAssignments: ["D2": b.id])
        XCTAssertEqual(s.activeSpace.id, a.id)
        XCTAssertEqual(s.space(forDisplay: "D2").id, a.id, "mainOnly ignores assignments")
        s.behaviour.multiDisplay = .perDisplay
        XCTAssertEqual(s.space(forDisplay: "D2").id, b.id)
        XCTAssertEqual(s.space(forDisplay: "D3").id, a.id)
        XCTAssertEqual(s.space(forDisplay: nil).id, a.id)
        s.displayAssignments["D4"] = UUID()
        XCTAssertEqual(s.space(forDisplay: "D4").id, a.id, "dangling assignment falls back")
    }

    func testActiveSpaceSetterUpdatesOrAppends() {
        var s = HarborSettings.makeDefault()
        var sp = s.activeSpace; sp.name = "Renamed"
        s.activeSpace = sp
        XCTAssertEqual(s.spaces.count, 1)
        XCTAssertEqual(s.spaces[0].name, "Renamed")
        let other = PresetCatalog.focus.makeSpace()
        s.activeSpace = other
        XCTAssertEqual(s.spaces.count, 2)
        XCTAssertEqual(s.activeSpaceID, other.id)
    }

    func testAppearanceOverride() {
        var space = PresetCatalog.everyday.makeSpace()
        var s = HarborSettings(spaces: [space])
        XCTAssertEqual(s.appearance(for: space), s.appearance)
        space.appearanceOverride = DockAppearance(material: .dark)
        s.updateSpace(space.id) { $0 = space }
        XCTAssertEqual(s.appearance(for: s.activeSpace).material, .dark)
    }

    func testExtensionStateDefault() {
        let s = HarborSettings.makeDefault()
        XCTAssertTrue(s.extensionState("nope").isEnabled)
        XCTAssertTrue(s.extensionState("nope").grantedPermissions.isEmpty)
    }

    // MARK: Presets

    func testPresetsAreValidAndUnique() {
        let ids = PresetCatalog.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        for p in PresetCatalog.all {
            XCTAssertEqual(PresetCatalog.preset(id: p.id)?.name, p.name)
            for mode in RowMode.allCases {
                let l = p.makeLayout(rowMode: mode)
                XCTAssertEqual(l, DockEditor.normalized(l), "\(p.id) \(mode) layout must already be normalized")
                XCTAssertTrue(l.apps.last?.content.isTrash ?? false)
                XCTAssertTrue(l.widgets.allSatisfy { $0.content.isWidget })
                XCTAssertEqual(Set(l.allItems.map(\.id)).count, l.allItems.count)
            }
            XCTAssertEqual(p.makeSpace().presetID, p.id)
        }
        XCTAssertNil(PresetCatalog.preset(id: "nope"))
    }

    func testOneRowUsesOneRowWidgets() {
        let l = PresetCatalog.everyday.makeLayout(rowMode: .one)
        XCTAssertEqual(l.widgets.count, PresetCatalog.everyday.oneRowWidgets.count)
        XCTAssertEqual(l.rowMode, .one)
    }

    func testBuiltinWidgetMetadata() {
        for w in BuiltinWidget.allCases {
            XCTAssertTrue(w.supportedSizes.contains(w.defaultSize))
            XCTAssertFalse(w.displayName.isEmpty)
            XCTAssertEqual(w.makeItem().widget?.extensionID, BuiltinWidget.extensionID)
            XCTAssertEqual(w.makeItem().widget?.kind, w.rawValue)
        }
    }

    // MARK: Models

    func testWidgetMetrics() {
        let m = WidgetMetrics(unit: 80, size: .medium, gap: 10)
        XCTAssertEqual(m.width, 170)
        XCTAssertEqual(m.cornerRadius, 20)
        XCTAssertEqual(WidgetMetrics(unit: 80, size: .large, gap: 10).width, 260)
        XCTAssertGreaterThanOrEqual(m.innerCornerRadius, 4)
        XCTAssertEqual(WidgetMetrics(unit: 40, size: .small, gap: 4).padding, 8)
        XCTAssertLessThan(WidgetSize.small, WidgetSize.large)
    }

    func testWidgetToneResolution() {
        XCTAssertEqual(WidgetTone.automatic.resolved(for: .light), .light)
        XCTAssertEqual(WidgetTone.automatic.resolved(for: .dark), .dark)
        XCTAssertEqual(WidgetTone.automatic.resolved(for: .clear), .glass)
        XCTAssertEqual(WidgetTone.automatic.resolved(for: .tinted), .glass)
        XCTAssertEqual(WidgetTone.colorful.resolved(for: .light), .colorful)
    }

    func testDockItemCodableRoundTrip() throws {
        let items: [DockItem] = [.app("a", "A"), .trash, .divider, DockItem(content: .spacer),
                                 DockItem(content: .folder(AppFolder(name: "F", apps: [AppReference(path: "/Applications/X.app", displayName: "X")]))),
                                 DockItem(content: .stack(.downloads)),
                                 .widget("ext", "k", .medium, style: WidgetStyle(tone: .glass, accent: .systemPink, variant: "v"))]
        let data = try JSONEncoder().encode(items)
        XCTAssertEqual(try JSONDecoder().decode([DockItem].self, from: data), items)
    }

    func testAppReferenceKeyAndRunningMatch() {
        let ref = AppReference(bundleIdentifier: "com.Apple.Safari", displayName: "Safari")
        XCTAssertEqual(ref.key, "com.Apple.Safari")
        XCTAssertTrue(RunningAppInfo(processID: 1, bundleIdentifier: "com.apple.safari", name: "Safari").matches(ref))
        let byPath = AppReference(path: "/Applications/X.app/", displayName: "X")
        XCTAssertTrue(RunningAppInfo(processID: 2, bundleIdentifier: nil, name: "X", path: "/Applications/X.app").matches(byPath))
        XCTAssertFalse(RunningAppInfo(processID: 3, bundleIdentifier: nil, name: "Y").matches(byPath))
    }

    func testLayoutShelfLookup() {
        let a = DockItem.app("a", "A"), w = BuiltinWidget.pixelPet.makeItem()
        var l = DockLayout(apps: [a], widgets: [w])
        XCTAssertEqual(l.shelf(containing: w.id)?.0, .widgets)
        XCTAssertEqual(l.shelf(containing: a.id)?.1, 0)
        XCTAssertNil(l.shelf(containing: UUID()))
        l[.widgets] = []
        XCTAssertTrue(l.widgets.isEmpty)
    }
}
