import XCTest
@testable import HarborCore

final class SettingsPresetDocumentTests: XCTestCase {
    func testRoundTripRegeneratesIDsAndKeepsContent() throws {
        let preset = PresetCatalog.developer
        let doc = PresetDocument(preset: preset, generator: "Harbor test", createdAt: Date(timeIntervalSince1970: 1_800_000_000))
        let data = try PresetDocumentCodec.encode(doc)
        let decoded = try PresetDocumentCodec.decode(data)
        XCTAssertEqual(decoded.name, "Developer")
        XCTAssertEqual(decoded.appearance?.material, .dark)
        XCTAssertEqual(decoded.layout.apps.count, doc.layout.apps.count)
        XCTAssertEqual(decoded.layout.widgets.map(\.content), doc.layout.widgets.map(\.content))
        let originalIDs = Set(doc.layout.allItems.map(\.id))
        XCTAssertTrue(Set(decoded.layout.allItems.map(\.id)).isDisjoint(with: originalIDs))
    }

    func testTwoImportsNeverShareIDs() throws {
        let data = try PresetDocumentCodec.encode(PresetDocument(preset: PresetCatalog.everyday))
        let a = try PresetDocumentCodec.decode(data), b = try PresetDocumentCodec.decode(data)
        XCTAssertTrue(Set(a.layout.allItems.map(\.id)).isDisjoint(with: Set(b.layout.allItems.map(\.id))))
    }

    func testNewerFormatIsRejectedWithHelpfulError() throws {
        var doc = PresetDocument(preset: PresetCatalog.minimal)
        doc.formatVersion = 99
        let data = try PresetDocumentCodec.encode(doc)
        XCTAssertThrowsError(try PresetDocumentCodec.decode(data)) { error in
            XCTAssertEqual(error as? PresetDocumentError, .newerFormat(99))
        }
    }

    func testGarbageIsUnreadable() {
        XCTAssertThrowsError(try PresetDocumentCodec.decode(Data("not json".utf8))) { error in
            guard case .unreadable? = error as? PresetDocumentError else { return XCTFail("\(error)") }
        }
    }

    func testEmptyNameIsInvalid() throws {
        var doc = PresetDocument(preset: PresetCatalog.minimal)
        doc.name = "   "
        XCTAssertThrowsError(try PresetDocumentCodec.decode(try PresetDocumentCodec.encode(doc)))
    }

    func testHandEditedLayoutIsNormalised() throws {
        // Two Trash items, trash first, a widget on the apps shelf.
        let layout = DockLayout(rowMode: .two,
                                apps: [.trash, .app("com.apple.Safari", "Safari"), .trash, BuiltinWidget.weather.makeItem()],
                                widgets: [])
        let doc = PresetDocument(name: "Messy", appearance: nil, layout: layout)
        let decoded = try PresetDocumentCodec.decode(try PresetDocumentCodec.encode(doc))
        XCTAssertEqual(decoded.layout.apps.filter { $0.content.isTrash }.count, 1)
        XCTAssertTrue(decoded.layout.apps.last?.content.isTrash ?? false)
        XCTAssertEqual(decoded.layout.widgets.count, 1)
    }

    func testAppearanceValuesAreClamped() throws {
        var appearance = DockAppearance()
        appearance.iconSize = 5000
        appearance.glassOpacity = -3
        let doc = PresetDocument(name: "Huge", appearance: appearance, layout: DockLayout())
        let decoded = try PresetDocumentCodec.decode(try PresetDocumentCodec.encode(doc))
        XCTAssertEqual(decoded.appearance?.iconSize, DockAppearance.iconSizeRange.upperBound)
        XCTAssertEqual(decoded.appearance?.glassOpacity, 0.2)
    }

    func testOversizedFileIsRejected() {
        let data = Data(count: PresetDocument.maxFileSize + 1)
        XCTAssertThrowsError(try PresetDocumentCodec.decode(data)) { XCTAssertEqual($0 as? PresetDocumentError, .tooLarge) }
    }

    func testSuggestedFileNameStripsIllegalCharacters() {
        let doc = PresetDocument(name: "Work/Play: v2", appearance: nil, layout: DockLayout())
        XCTAssertEqual(PresetDocumentCodec.suggestedFileName(for: doc), "Work-Play- v2.harborpreset")
    }

    func testMakeSpaceCarriesAppearanceOverride() throws {
        let doc = try PresetDocumentCodec.decode(try PresetDocumentCodec.encode(PresetDocument(preset: PresetCatalog.studio)))
        let space = PresetDocumentCodec.makeSpace(from: doc)
        XCTAssertEqual(space.name, "Studio")
        XCTAssertEqual(space.appearanceOverride?.material, .tinted)
    }

    func testSettingsArchiveRoundTripAndRepair() throws {
        var settings = HarborSettings.makeDefault()
        settings.displayAssignments["display-1"] = UUID() // stale
        settings.displayAssignments["display-2"] = settings.spaces[0].id
        let data = try SettingsArchive.encode(settings)
        let back = try SettingsArchive.decode(data)
        XCTAssertEqual(back.spaces, settings.spaces)
        XCTAssertEqual(back.displayAssignments.count, 1)
        XCTAssertEqual(back.displayAssignments["display-2"], settings.spaces[0].id)
    }
}
