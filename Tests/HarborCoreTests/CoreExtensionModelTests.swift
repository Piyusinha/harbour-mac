import XCTest
@testable import HarborCore

final class CoreExtensionModelTests: XCTestCase {
    // MARK: SemanticVersion
    func testSemVerParsing() {
        XCTAssertEqual(SemanticVersion("1.2.3"), SemanticVersion(1, 2, 3))
        XCTAssertEqual(SemanticVersion("v2"), SemanticVersion(2, 0, 0))
        XCTAssertEqual(SemanticVersion("1.4"), SemanticVersion(1, 4, 0))
        XCTAssertEqual(SemanticVersion("1.0.0-beta.2+build5")?.prerelease, "beta.2")
        XCTAssertNil(SemanticVersion("1.2.3.4"))
        XCTAssertNil(SemanticVersion("a.b"))
        XCTAssertNil(SemanticVersion("1.-1"))
        XCTAssertNil(SemanticVersion("1.0.0-"))
        XCTAssertNil(SemanticVersion(""))
    }

    func testSemVerOrdering() {
        XCTAssertLessThan(SemanticVersion("1.0.0")!, SemanticVersion("1.0.1")!)
        XCTAssertLessThan(SemanticVersion("1.9.0")!, SemanticVersion("1.10.0")!)
        XCTAssertLessThan(SemanticVersion("1.0.0-beta")!, SemanticVersion("1.0.0")!)
        XCTAssertLessThan(SemanticVersion("1.0.0-beta.2")!, SemanticVersion("1.0.0-beta.10")!)
        XCTAssertFalse(SemanticVersion("1.0.0")! < SemanticVersion("1.0.0")!)
        XCTAssertEqual(SemanticVersion(1, 2, 3, prerelease: "rc1").description, "1.2.3-rc1")
    }

    func testSemVerCodable() throws {
        let data = try JSONEncoder().encode([SemanticVersion(1, 2, 3)])
        XCTAssertEqual(String(data: data, encoding: .utf8), "[\"1.2.3\"]")
        XCTAssertThrowsError(try JSONDecoder().decode([SemanticVersion].self, from: Data("[\"x\"]".utf8)))
    }

    // MARK: Permissions
    func testPermissionCodingRoundTrip() throws {
        let perms: [ExtensionPermission] = [.calendar, .runScript, .network(hosts: ["b.com", "a.com"]), .fileRead(paths: ["~/Docs"]),
                                            .automation(bundleID: "com.apple.Music"), .localSocket(name: "claude"), .screenRecording]
        let data = try JSONEncoder().encode(perms)
        XCTAssertEqual(try JSONDecoder().decode([ExtensionPermission].self, from: data), perms)
    }

    func testPermissionDecodingFromManifestJSON() throws {
        let json = #"["calendar", {"network": ["api.github.com"]}, {"automation": "com.spotify.client"}, "network"]"#
        let perms = try JSONDecoder().decode([ExtensionPermission].self, from: Data(json.utf8))
        XCTAssertEqual(perms, [.calendar, .network(hosts: ["api.github.com"]), .automation(bundleID: "com.spotify.client"), .network(hosts: [])])
        XCTAssertThrowsError(try JSONDecoder().decode([ExtensionPermission].self, from: Data(#"["teleport"]"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode([ExtensionPermission].self, from: Data(#"[{"weird": 1}]"#.utf8)))
    }

    func testPermissionKeysStableAndSorted() {
        XCTAssertEqual(ExtensionPermission.network(hosts: ["b", "a"]).key, "network:a,b")
        XCTAssertEqual(ExtensionPermission.network(hosts: ["a", "b"]).key, ExtensionPermission.network(hosts: ["b", "a"]).key)
        XCTAssertGreaterThan(ExtensionPermission.runScript.risk, ExtensionPermission.systemStats.risk)
        XCTAssertFalse(ExtensionPermission.calendar.title.isEmpty)
    }

    // MARK: Manifest
    private let sampleJSON = """
    {
      "id": "com.example.github-stars", "name": "GitHub Stars", "version": "1.0.0", "author": "Jane",
      "description": "Stars", "icon": "star", "runtime": "script", "entry": "stars.sh", "minHarborVersion": "0.9",
      "permissions": ["runScript", {"network": ["api.github.com"]}],
      "widgets": [{"kind": "stars", "name": "Stars", "sizes": ["S","M"], "defaultSize": "S", "refreshInterval": 300}],
      "settings": [{"key": "repo", "label": "Repository", "type": "text", "default": "apple/swift"}]
    }
    """

    func testManifestDecoding() throws {
        let m = try ExtensionManifest.decode(from: Data(sampleJSON.utf8))
        XCTAssertEqual(m.id, "com.example.github-stars")
        XCTAssertEqual(m.summary, "Stars")
        XCTAssertEqual(m.symbolName, "star")
        XCTAssertEqual(m.runtime, .script)
        XCTAssertEqual(m.minimumHarborVersion, SemanticVersion(0, 9, 0))
        XCTAssertEqual(m.widgets.first?.sizes, [.small, .medium])
        XCTAssertEqual(m.settings.first?.defaultValue, "apple/swift")
        XCTAssertEqual(m.dockItems, [])
        XCTAssertNotNil(m.widget(kind: "stars"))
    }

    func testManifestEncodeDecodeRoundTrip() throws {
        let m = try ExtensionManifest.decode(from: Data(sampleJSON.utf8))
        let again = try ExtensionManifest.decode(from: JSONEncoder().encode(m))
        XCTAssertEqual(m, again)
    }

    private func validator(files: Set<String>? = ["stars.sh"]) -> ManifestValidator {
        ManifestValidator(hostVersion: SemanticVersion(1, 0, 0), availableFiles: files)
    }

    func testValidManifestHasNoErrors() throws {
        let m = try ExtensionManifest.decode(from: Data(sampleJSON.utf8))
        XCTAssertTrue(validator().isLoadable(m), "\(validator().validate(m))")
    }

    func testValidatorCatchesProblems() throws {
        var m = try ExtensionManifest.decode(from: Data(sampleJSON.utf8))
        m.id = "bad id"
        m.name = " "
        m.minimumHarborVersion = SemanticVersion(9, 0, 0)
        m.entry = "../escape.sh"
        m.permissions = [.network(hosts: [])]
        m.widgets = [WidgetContribution(kind: "x", name: "X", sizes: [.small], defaultSize: .large, refreshInterval: 0.2),
                     WidgetContribution(kind: "x", name: "X2", sizes: [])]
        let fields = Set(validator().validate(m).map(\.field))
        for f in ["id", "name", "minHarborVersion", "entry", "permissions", "widgets[0].defaultSize", "widgets[1].kind", "widgets[1].sizes", "widgets[0].refreshInterval"] {
            XCTAssertTrue(fields.contains(f), "missing issue for \(f): \(fields)")
        }
        XCTAssertFalse(validator().isLoadable(m))
    }

    func testValidatorMissingEntryFileAndReservedNamespace() throws {
        var m = try ExtensionManifest.decode(from: Data(sampleJSON.utf8))
        XCTAssertTrue(validator(files: []).validate(m).contains { $0.field == "entry" })
        m.id = "harbor.sneaky"
        XCTAssertTrue(validator().validate(m).contains { $0.field == "id" })
        m.runtime = .builtin
        XCTAssertFalse(validator().validate(m).contains { $0.field == "id" })
    }

    func testValidatorRequiresContributions() {
        let m = ExtensionManifest(id: "com.a.b", name: "Empty", version: SemanticVersion(1), runtime: .builtin)
        XCTAssertTrue(validator().validate(m).contains { $0.field == "widgets" })
    }

    // MARK: Status
    func testStatusResolution() throws {
        let m = try ExtensionManifest.decode(from: Data(sampleJSON.utf8))
        let r = ExtensionStatusResolver(validator: validator())
        let granted = ExtensionUserState(grantedPermissions: Set(m.permissions.map(\.key)))
        XCTAssertEqual(r.status(for: m, state: granted), .enabled)
        XCTAssertEqual(r.status(for: m, state: ExtensionUserState(isEnabled: false)), .disabled)
        XCTAssertEqual(r.status(for: m, state: ExtensionUserState()), .needsPermission(m.permissions))
        XCTAssertEqual(r.status(for: m, state: granted, latestVersion: SemanticVersion(2)), .updateAvailable(SemanticVersion(2)))
        XCTAssertEqual(r.status(for: m, state: granted, latestVersion: SemanticVersion(0, 1)), .enabled)
        XCTAssertEqual(r.status(for: m, state: granted, loadError: "boom"), .error("boom"))
        var future = m; future.minimumHarborVersion = SemanticVersion(5)
        if case .incompatible = r.status(for: future, state: granted) {} else { XCTFail("expected incompatible") }
        XCTAssertTrue(ExtensionStatus.updateAvailable(SemanticVersion(2)).isRunnable)
        XCTAssertFalse(ExtensionStatus.needsPermission([]).isRunnable)
    }

    func testWidgetPhaseTerminal() {
        XCTAssertTrue(WidgetPhase.ready.isTerminal)
        XCTAssertTrue(WidgetPhase.empty("x").isTerminal)
        XCTAssertFalse(WidgetPhase.loading.isTerminal)
        XCTAssertFalse(WidgetPhase.error("x").isTerminal)
    }
}
