import XCTest
@testable import HarborCore

/// Pure logic behind the Extensions screens and the SDK-board manifest short form.
final class ExtensionPresentationTests: XCTestCase {
    private func manifest(widgets: [WidgetContribution] = [WidgetContribution(kind: "w", name: "W")],
                          dockItems: [DockItemContribution] = [], kind: ExtensionKind? = nil,
                          author: String? = "Kelp & Co", summary: String? = nil) -> ExtensionManifest {
        ExtensionManifest(id: "com.kelp.net", name: "Network meter", version: SemanticVersion(1, 2, 0), author: author, summary: summary,
                          runtime: .script, entry: "net.sh", permissions: [.runScript], widgets: widgets, dockItems: dockItems, kind: kind)
    }

    // MARK: Gallery kind

    func testGalleryKindInference() {
        XCTAssertEqual(manifest().galleryKind, .widget)
        XCTAssertEqual(manifest(widgets: [], dockItems: [DockItemContribution(kind: "d", name: "D")]).galleryKind, .tool)
        XCTAssertEqual(manifest(widgets: [], dockItems: []).galleryKind, .widget)
        XCTAssertEqual(manifest(kind: .stack).galleryKind, .stack)
        XCTAssertEqual(ExtensionKind.allCases.map(\.displayName), ["Widget", "Stack", "Tool"])
    }

    func testRuntimeInferredFromEntry() {
        XCTAssertEqual(ExtensionRuntime.inferred(fromEntry: "index.html"), .web)
        XCTAssertEqual(ExtensionRuntime.inferred(fromEntry: "w/Index.HTM"), .web)
        XCTAssertEqual(ExtensionRuntime.inferred(fromEntry: "stars.sh"), .script)
        XCTAssertEqual(ExtensionRuntime.inferred(fromEntry: "tool.py"), .script)
        XCTAssertEqual(ExtensionRuntime.inferred(fromEntry: "ClipboardShelf"), .native)
        XCTAssertEqual(ExtensionRuntime.inferred(fromEntry: "Mine.bundle"), .native)
        XCTAssertEqual(ExtensionRuntime.inferred(fromEntry: nil), .native)
        XCTAssertEqual(ExtensionRuntime.inferred(fromEntry: ""), .native)
    }

    // MARK: Sizes

    func testNearestSupportedSize() {
        let sl = WidgetContribution(kind: "a", name: "A", sizes: [.large, .small], defaultSize: .small)
        XCTAssertEqual(sl.nearestSupportedSize(to: .small), .small)
        XCTAssertEqual(sl.nearestSupportedSize(to: .large), .large)
        XCTAssertEqual(sl.nearestSupportedSize(to: .medium), .small, "ties go to the smaller size")
        let onlyL = WidgetContribution(kind: "b", name: "B", sizes: [.large], defaultSize: .large)
        XCTAssertEqual(onlyL.nearestSupportedSize(to: .small), .large)
        let onlyM = WidgetContribution(kind: "c", name: "C", sizes: [.medium], defaultSize: .medium)
        XCTAssertEqual(onlyM.nearestSupportedSize(to: .large), .medium)
        let none = WidgetContribution(kind: "d", name: "D", sizes: [], defaultSize: .medium)
        XCTAssertEqual(none.nearestSupportedSize(to: .large), .medium)
    }

    // MARK: Installed list

    func testPillTitlesAndTones() {
        let cases: [(ExtensionStatus, String, ExtensionPillTone)] = [
            (.enabled, "Installed", .installed), (.disabled, "Disabled", .disabled),
            (.updateAvailable(SemanticVersion(2)), "Update", .update), (.error("x"), "Error", .error),
            (.incompatible("x"), "Incompatible", .error), (.needsPermission([.calendar]), "Needs permission", .attention),
        ]
        for (status, title, tone) in cases {
            XCTAssertEqual(status.pillTitle, title)
            XCTAssertEqual(status.pillTone, tone)
        }
    }

    func testRowActions() {
        XCTAssertNil(ExtensionStatus.enabled.rowAction(isBuiltin: true, isEnabled: true))
        XCTAssertEqual(ExtensionStatus.enabled.rowAction(isBuiltin: false, isEnabled: true), .open)
        XCTAssertEqual(ExtensionStatus.disabled.rowAction(isBuiltin: true, isEnabled: false), .enable)
        XCTAssertEqual(ExtensionStatus.updateAvailable(SemanticVersion(2)).rowAction(isBuiltin: false, isEnabled: true), .update)
        XCTAssertEqual(ExtensionStatus.error("boom").rowAction(isBuiltin: false, isEnabled: true), .retry)
        XCTAssertNil(ExtensionStatus.incompatible("old").rowAction(isBuiltin: false, isEnabled: true))
        XCTAssertEqual(ExtensionStatus.needsPermission([.calendar]).rowAction(isBuiltin: false, isEnabled: true), .review)
        XCTAssertEqual(ExtensionStatus.needsPermission([.calendar]).rowAction(isBuiltin: false, isEnabled: false), .enable)
        XCTAssertEqual(ExtensionRowAction.review.title, "Review…")
    }

    func testRowNotes() {
        let m = manifest(summary: "adds GPU and fan speed")
        XCTAssertEqual(ExtensionRowNote.text(manifest: m, status: .enabled, isBuiltin: false), "Kelp & Co · version 1.2.0")
        XCTAssertEqual(ExtensionRowNote.text(manifest: manifest(author: nil), status: .enabled, isBuiltin: false), "version 1.2.0")
        XCTAssertEqual(ExtensionRowNote.text(manifest: m, status: .enabled, isBuiltin: true), "Built in · adds GPU and fan speed")
        XCTAssertEqual(ExtensionRowNote.text(manifest: manifest(), status: .enabled, isBuiltin: true), "Built in")
        XCTAssertEqual(ExtensionRowNote.text(manifest: m, status: .updateAvailable(SemanticVersion(1, 3, 0)), isBuiltin: false),
                       "Version 1.2.0 → 1.3.0 · adds GPU and fan speed")
        XCTAssertEqual(ExtensionRowNote.text(manifest: manifest(), status: .updateAvailable(SemanticVersion(2)), isBuiltin: false),
                       "Version 1.2.0 → 2.0.0")
        XCTAssertEqual(ExtensionRowNote.text(manifest: m, status: .error("Script exited with status 1"), isBuiltin: false),
                       "Script exited with status 1")
        XCTAssertEqual(ExtensionRowNote.text(manifest: m, status: .enabled, isBuiltin: false, lastError: "Timed out"), "Timed out")
        XCTAssertEqual(ExtensionRowNote.text(manifest: m, status: .enabled, isBuiltin: false, lastError: ""), "Kelp & Co · version 1.2.0")
        XCTAssertTrue(ExtensionRowNote.text(manifest: m, status: .disabled, isBuiltin: false).hasPrefix("Turned off by you"))
        XCTAssertEqual(ExtensionRowNote.text(manifest: m, status: .needsPermission([.calendar, .notifications]), isBuiltin: false),
                       "Needs permission to read your calendars, show notifications")
    }

    func testPermissionTintsMatchCanvas() {
        XCTAssertEqual(ExtensionPermission.clipboard.tint, RGBAColor(hex: "#0A84FF"))
        XCTAssertEqual(ExtensionPermission.accessibility.tint, RGBAColor(hex: "#5E5CE6"))
        XCTAssertEqual(ExtensionPermission.localSocket(name: "claude").tint, RGBAColor(hex: "#30D158"))
        XCTAssertEqual(ExtensionPermission.notifications.tint, RGBAColor(hex: "#FF3B30"))
        XCTAssertEqual(ExtensionPermission.screenRecording.tint, RGBAColor(hex: "#FF375F"))
        XCTAssertEqual(ExtensionPermission.fileRead(paths: ["~"]).tint, RGBAColor(hex: "#FF9F0A"))
        XCTAssertEqual(ExtensionPermission.nothingExtraTint, RGBAColor(hex: "#8E8E93"))
    }

    // MARK: Manifest short form (SDK board)

    /// The manifest exactly as drawn on the SDK board.
    private let boardManifest = """
    {
      "id": "com.tidepool.clipboard-shelf",
      "name": "Clipboard shelf",
      "version": "1.4.0",
      "kind": "stack",
      "entry": "ClipboardShelf",
      "sizes": ["S", "M", "L"],
      "minHarbor": "0.3",
      "permissions": ["clipboard", "accessibility"],
      "refresh": { "every": 2 },
      "settings": [
        { "key": "limit", "type": "int",
          "default": 20, "label": "Items to keep" }
      ]
    }
    """

    func testBoardManifestDecodes() throws {
        let m = try ExtensionManifest.decode(from: Data(boardManifest.utf8))
        XCTAssertEqual(m.kind, .stack)
        XCTAssertEqual(m.galleryKind, .stack)
        XCTAssertEqual(m.runtime, .native)
        XCTAssertEqual(m.minimumHarborVersion, SemanticVersion(0, 3, 0))
        XCTAssertEqual(m.permissions, [.clipboard, .accessibility])
        XCTAssertEqual(m.widgets.count, 1)
        XCTAssertEqual(m.widgets.first?.kind, "main")
        XCTAssertEqual(m.widgets.first?.name, "Clipboard shelf")
        XCTAssertEqual(m.widgets.first?.sizes, [.small, .medium, .large])
        XCTAssertEqual(m.widgets.first?.defaultSize, .small)
        XCTAssertEqual(m.widgets.first?.refreshInterval, 2)
        XCTAssertEqual(m.settings.first?.type, .number)
        XCTAssertEqual(m.settings.first?.defaultValue, .number(20))
        let v = ManifestValidator(hostVersion: SemanticVersion(1), availableFiles: ["ClipboardShelf"])
        XCTAssertTrue(v.isLoadable(m), "\(v.validate(m))")
    }

    func testShortFormRoundTripsThroughCanonicalForm() throws {
        let m = try ExtensionManifest.decode(from: Data(boardManifest.utf8))
        let data = try JSONEncoder().encode(m)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNotNil(json["widgets"], "encoding always writes the canonical widgets array")
        XCTAssertEqual(json["minHarborVersion"] as? String, "0.3.0")
        XCTAssertEqual(json["kind"] as? String, "stack")
        XCTAssertEqual(try ExtensionManifest.decode(from: data), m)
    }

    func testShortFormDetails() throws {
        let explicit = #"{"id":"com.a.b","name":"N","version":"1","runtime":"script","entry":"x.sh","minHarborVersion":"2.0","minHarbor":"0.1","sizes":["M","L"],"defaultSize":"L","widgets":[{"kind":"k","name":"K","sizes":["S"],"defaultSize":"S"}]}"#
        let m = try ExtensionManifest.decode(from: Data(explicit.utf8))
        XCTAssertEqual(m.minimumHarborVersion, SemanticVersion(2), "canonical key wins over the alias")
        XCTAssertEqual(m.widgets.map(\.kind), ["k"], "an explicit widgets array wins over the short form")
        XCTAssertEqual(m.runtime, .script)

        let short = #"{"id":"com.a.b","name":"N","version":"1","entry":"index.html","sizes":["M","L"],"defaultSize":"L"}"#
        let s = try ExtensionManifest.decode(from: Data(short.utf8))
        XCTAssertEqual(s.runtime, .web)
        XCTAssertEqual(s.widgets.first?.defaultSize, .large)
        XCTAssertNil(s.widgets.first?.refreshInterval)
        XCTAssertNil(s.kind)

        let noWidgets = #"{"id":"com.a.b","name":"N","version":"1","entry":"a.sh"}"#
        XCTAssertEqual(try ExtensionManifest.decode(from: Data(noWidgets.utf8)).widgets, [])
        XCTAssertThrowsError(try ExtensionManifest.decode(from: Data(#"{"id":"com.a.b","name":"N","version":"1","kind":"gadget"}"#.utf8)))
    }

    func testSettingTypeAliases() throws {
        let pairs: [(String, ConfigField.FieldType)] = [
            ("int", .number), ("Integer", .number), ("double", .number), ("number", .number),
            ("bool", .toggle), ("boolean", .toggle), ("toggle", .toggle), ("string", .text), ("text", .text),
            ("choice", .choice), ("color", .color), ("path", .path), ("secret", .secret),
        ]
        for (raw, expected) in pairs {
            let json = #"{"key":"k","label":"L","type":"\#(raw)"}"#
            XCTAssertEqual(try JSONDecoder().decode(ConfigField.self, from: Data(json.utf8)).type, expected, raw)
        }
        XCTAssertThrowsError(try JSONDecoder().decode(ConfigField.self, from: Data(#"{"key":"k","label":"L","type":"slider"}"#.utf8)))
        // Encoding writes the canonical name.
        let encoded = try JSONEncoder().encode(ConfigField(key: "k", label: "L", type: .toggle))
        XCTAssertTrue(String(decoding: encoded, as: UTF8.self).contains(#""type":"toggle""#))
    }
}
