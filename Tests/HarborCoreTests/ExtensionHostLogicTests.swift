import XCTest
@testable import HarborCore

final class ExtensionHostLogicTests: XCTestCase {
    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("harbor-ext-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tmp) }

    private func write(_ rel: String, _ text: String) throws {
        let url = tmp.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private let scriptManifest = """
    {"id":"com.example.uptime","name":"Uptime","version":"1.0.0","runtime":"script","entry":"uptime.sh",
     "permissions":["runScript"],"widgets":[{"kind":"uptime","name":"Uptime","sizes":["S","M"],"defaultSize":"S","refreshInterval":60}]}
    """

    func testScannerFindsValidAndBroken() throws {
        try write("uptime/manifest.json", scriptManifest)
        try write("uptime/uptime.sh", "#!/bin/sh\nuptime\n")
        try write("broken/manifest.json", "{\"id\": 3}")
        try write("noentry/manifest.json", scriptManifest.replacingOccurrences(of: "com.example.uptime", with: "com.example.noentry"))
        try write("not-an-extension/readme.txt", "hi")
        let found = ExtensionScanner(validator: ManifestValidator(hostVersion: SemanticVersion(1))).scan(root: tmp)
        XCTAssertEqual(found.map { $0.folder.lastPathComponent }, ["broken", "noentry", "uptime"])
        let byName = Dictionary(uniqueKeysWithValues: found.map { ($0.folder.lastPathComponent, $0) })
        XCTAssertTrue(byName["uptime"]!.isLoadable)
        XCTAssertTrue(byName["uptime"]!.files.contains("uptime.sh"))
        XCTAssertNotNil(byName["broken"]!.loadError)
        XCTAssertFalse(byName["noentry"]!.isLoadable)
        XCTAssertTrue(byName["noentry"]!.issues.contains { $0.field == "entry" })
    }

    func testEntryURLStaysInside() throws {
        try write("ext/index.html", "<p>")
        let folder = tmp.appendingPathComponent("ext")
        XCTAssertNotNil(ExtensionPaths.entryURL(folder: folder, entry: "index.html"))
        XCTAssertNil(ExtensionPaths.entryURL(folder: folder, entry: "../x"))
        XCTAssertNil(ExtensionPaths.entryURL(folder: folder, entry: "/etc/passwd"))
        XCTAssertNil(ExtensionPaths.entryURL(folder: folder, entry: nil))
        XCTAssertTrue(ExtensionPaths.isInside(folder.appendingPathComponent("a/b.png"), folder: folder))
        XCTAssertFalse(ExtensionPaths.isInside(tmp.appendingPathComponent("ext2/a"), folder: folder))
        XCTAssertEqual(ExtensionPaths.folderName(for: "com.ex/../a b"), "com.ex-..-a-b")
    }

    func testFileKeyValueStorePersists() {
        let url = tmp.appendingPathComponent("store/data.json")
        let a = FileKeyValueStore(fileURL: url)
        a.set("hello", forKey: "greeting")
        a.set(.number(3), forKey: "n")
        a.set(nil, forKey: "n")
        let b = FileKeyValueStore(fileURL: url)
        XCTAssertEqual(b.value(forKey: "greeting"), "hello")
        XCTAssertNil(b.value(forKey: "n"))
        b.maxBytes = 10
        b.set(.string(String(repeating: "x", count: 100)), forKey: "big")
        XCTAssertNil(b.value(forKey: "big"))
    }

    private func manifest(_ perms: [ExtensionPermission], runtime: ExtensionRuntime = .script) -> ExtensionManifest {
        ExtensionManifest(id: "com.example.t", name: "T", version: SemanticVersion(1), runtime: runtime, entry: "a.sh", permissions: perms,
                          widgets: [WidgetContribution(kind: "k", name: "K")])
    }

    func testGrantsFollowPermissions() {
        let m = manifest([.mediaControl, .calendar, .location, .runScript])
        let g = ExtensionPolicy.grants(manifest: m, granted: [ExtensionPermission.mediaControl.key, ExtensionPermission.location.key], trustedBuiltin: false)
        XCTAssertTrue(g.nowPlaying)
        XCTAssertTrue(g.weather)
        XCTAssertFalse(g.calendar)
        XCTAssertFalse(g.systemStats)
        // Granted but undeclared permission does nothing.
        let g2 = ExtensionPolicy.grants(manifest: m, granted: [ExtensionPermission.systemStats.key], trustedBuiltin: false)
        XCTAssertFalse(g2.systemStats)
        XCTAssertEqual(ExtensionPolicy.grants(manifest: m, granted: [], trustedBuiltin: true), .all)
    }

    func testEffectiveStateForBuiltins() {
        let m = manifest([.localSocket(name: "claude")], runtime: .builtin)
        let optIn = ExtensionPolicy.effectiveState(manifest: m, state: ExtensionUserState(), isBuiltin: true, enabledByDefault: false)
        XCTAssertFalse(optIn.isEnabled)
        XCTAssertTrue(optIn.grantedPermissions.isEmpty)
        let trusted = ExtensionPolicy.effectiveState(manifest: m, state: ExtensionUserState(), isBuiltin: true, enabledByDefault: true)
        XCTAssertTrue(trusted.isEnabled)
        XCTAssertTrue(trusted.grantedPermissions.contains("localSocket:claude"))
        // Once the user touched the state, it is respected.
        let touched = ExtensionPolicy.granting([.localSocket(name: "claude")], to: ExtensionUserState())
        XCTAssertTrue(ExtensionPolicy.effectiveState(manifest: m, state: touched, isBuiltin: true, enabledByDefault: false).isEnabled)
        let resolver = ExtensionStatusResolver(validator: ManifestValidator(hostVersion: SemanticVersion(1)))
        XCTAssertEqual(resolver.status(for: m, state: touched), .enabled)
        XCTAssertEqual(resolver.status(for: m, state: optIn), .disabled)
    }

    func testGrantDenyRoundTrip() {
        var s = ExtensionPolicy.denying([.calendar], to: ExtensionUserState())
        XCTAssertTrue(s.deniedPermissions.contains("calendar"))
        s = ExtensionPolicy.granting([.calendar], to: s)
        XCTAssertTrue(s.grantedPermissions.contains("calendar"))
        XCTAssertFalse(s.deniedPermissions.contains("calendar"))
    }

    func testHosts() {
        let m = manifest([.network(hosts: ["api.github.com", "*.example.com"]), .runScript])
        let granted = Set(m.permissions.map(\.key))
        let hosts = ExtensionPolicy.allowedHosts(manifest: m, granted: granted)
        XCTAssertEqual(hosts?.count, 2)
        XCTAssertTrue(ExtensionPolicy.isHostAllowed("API.github.com", allowed: hosts))
        XCTAssertTrue(ExtensionPolicy.isHostAllowed("cdn.example.com", allowed: hosts))
        XCTAssertTrue(ExtensionPolicy.isHostAllowed("example.com", allowed: hosts))
        XCTAssertFalse(ExtensionPolicy.isHostAllowed("evil.com", allowed: hosts))
        XCTAssertEqual(ExtensionPolicy.allowedHosts(manifest: m, granted: []), [])
        let broad = manifest([.network(hosts: [])])
        XCTAssertNil(ExtensionPolicy.allowedHosts(manifest: broad, granted: Set(broad.permissions.map(\.key))))
    }

    func testScriptEnvironment() {
        let env = ExtensionPolicy.scriptEnvironment(manifest: manifest([.runScript]), size: .medium, tone: .dark, kind: "k",
                                                    configuration: ["city": "Lisbon"], supportDirectory: "/tmp/s", hostVersion: SemanticVersion(1, 2, 3),
                                                    base: ["PATH": "/usr/bin", "SECRET_TOKEN": "x", "HOME": "/Users/me"])
        XCTAssertEqual(env["HARBOR_SIZE"], "M")
        XCTAssertEqual(env["HARBOR_TONE"], "dark")
        XCTAssertEqual(env["HARBOR_CONFIG_JSON"], #"{"city":"Lisbon"}"#)
        XCTAssertEqual(env["HARBOR_VERSION"], "1.2.3")
        XCTAssertNil(env["SECRET_TOKEN"])
        XCTAssertTrue(env["PATH"]!.hasPrefix("/opt/homebrew/bin"))
    }

    func testResolvedConfigurationPrecedence() {
        var m = manifest([.runScript])
        m.settings = [ConfigField(key: "a", label: "A", type: .text, defaultValue: "default"),
                      ConfigField(key: "b", label: "B", type: .number, defaultValue: 1),
                      ConfigField(key: "c", label: "C", type: .toggle)]
        let c = ExtensionPolicy.resolvedConfiguration(manifest: m, settings: ["b": 2, "x": "s"], instance: ["a": "inst"])
        XCTAssertEqual(c["a"], "inst")
        XCTAssertEqual(c["b"], 2)
        XCTAssertEqual(c["x"], "s")
        XCTAssertNil(c["c"])
    }

    func testWebBridgeMessages() {
        XCTAssertEqual(WebBridgeMessage.parse(["type": "setBadge", "value": "3"]), .setBadge("3", bundleID: nil))
        XCTAssertEqual(WebBridgeMessage.parse(["type": "setProgress", "value": 2.0, "bundleID": "com.a"]), .setProgress(1, bundleID: "com.a"))
        XCTAssertEqual(WebBridgeMessage.parse(["type": "phase", "value": "empty", "message": "None"]), .phase(.empty("None")))
        XCTAssertEqual(WebBridgeMessage.parse(["type": "store", "key": "k"]), .store(key: "k", value: nil))
        XCTAssertNil(WebBridgeMessage.parse(["type": "setProgress", "value": 1.0]))
        XCTAssertNil(WebBridgeMessage.parse("nope"))
    }
}
