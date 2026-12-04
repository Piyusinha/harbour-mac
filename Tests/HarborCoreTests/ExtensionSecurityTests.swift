import XCTest
@testable import HarborCore

/// Pure checks from the extension security review (Docs/notes/extensions.md).
final class ExtensionSecurityTests: XCTestCase {
    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("harbor-sec-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tmp) }

    private func write(_ rel: String, _ text: String = "x") throws {
        let url = tmp.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func manifest(_ json: String) throws -> ExtensionManifest { try ExtensionManifest.decode(from: Data(json.utf8)) }

    // MARK: Paths

    func testSafeFolderName() {
        XCTAssertEqual(ExtensionPaths.safeFolderName(for: ".."), "_..")
        XCTAssertEqual(ExtensionPaths.safeFolderName(for: "."), "_.")
        XCTAssertEqual(ExtensionPaths.safeFolderName(for: ""), "_")
        XCTAssertEqual(ExtensionPaths.safeFolderName(for: ".hidden"), "_.hidden")
        XCTAssertEqual(ExtensionPaths.safeFolderName(for: "com.example.a"), "com.example.a")
        XCTAssertEqual(ExtensionPaths.safeFolderName(for: "../../etc"), "_..-..-etc")
    }

    func testEscapingSymlinksAreFound() throws {
        try write("ext/index.html")
        try write("ext/sub/a.css")
        try write("outside/secret.txt")
        let ext = tmp.appendingPathComponent("ext")
        let fm = FileManager.default
        try fm.createSymbolicLink(atPath: ext.appendingPathComponent("inside-link").path, withDestinationPath: "sub/a.css")
        try fm.createSymbolicLink(atPath: ext.appendingPathComponent("sub/escape").path, withDestinationPath: "../../outside/secret.txt")
        try fm.createSymbolicLink(atPath: ext.appendingPathComponent("abs").path, withDestinationPath: "/etc")
        XCTAssertEqual(Set(ExtensionPaths.escapingSymlinks(in: ext)), ["abs", "sub/escape"])

        try fm.createDirectory(at: tmp.appendingPathComponent("root"), withIntermediateDirectories: true)
        try write("root/ok/manifest.json", """
        {"id":"com.example.ok","name":"OK","version":"1.0.0","runtime":"web","entry":"index.html",
         "widgets":[{"kind":"main","name":"Main","sizes":["S"],"defaultSize":"S"}]}
        """)
        try write("root/ok/index.html")
        let okFolder = tmp.appendingPathComponent("root/ok")
        let scanner = ExtensionScanner(validator: ManifestValidator(hostVersion: SemanticVersion(1)))
        XCTAssertTrue(scanner.inspect(folder: okFolder).isLoadable)
        try fm.createSymbolicLink(atPath: okFolder.appendingPathComponent("ssh").path, withDestinationPath: NSHomeDirectory())
        let bad = scanner.inspect(folder: okFolder)
        XCTAssertFalse(bad.isLoadable)
        XCTAssertTrue(bad.issues.contains { $0.field == "files" && $0.message.contains("ssh") })
    }

    func testDirectChild() {
        let root = URL(fileURLWithPath: "/a/Extensions")
        XCTAssertTrue(ExtensionPaths.isDirectChild(URL(fileURLWithPath: "/a/Extensions/com.x"), of: root))
        XCTAssertFalse(ExtensionPaths.isDirectChild(URL(fileURLWithPath: "/a/Extensions"), of: root))
        XCTAssertFalse(ExtensionPaths.isDirectChild(URL(fileURLWithPath: "/a/Extensions/com.x/y"), of: root))
        XCTAssertFalse(ExtensionPaths.isDirectChild(URL(fileURLWithPath: "/a/Extensions/../b"), of: root))
        XCTAssertFalse(ExtensionPaths.isDirectChild(URL(fileURLWithPath: "/a/Extensions2/x"), of: root))
    }

    func testOversizedManifestIsRejected() throws {
        try write("big/manifest.json", String(repeating: " ", count: ExtensionScanner.maxManifestBytes + 1))
        let d = ExtensionScanner(validator: ManifestValidator(hostVersion: SemanticVersion(1))).inspect(folder: tmp.appendingPathComponent("big"))
        XCTAssertNil(d.manifest)
        XCTAssertNotNil(d.loadError)
    }

    // MARK: Manifest

    func testValidatorRejectsBadHostsAndEntries() throws {
        let v = ManifestValidator(hostVersion: SemanticVersion(1))
        let bad = try manifest("""
        {"id":"com.example.w","name":"W","version":"1.0.0","runtime":"web","entry":"a\\\\..\\\\b.html",
         "permissions":[{"network":["https://evil.com/x", "ok.example.com", "*.example.org", "a.com:443", "*"]}],
         "widgets":[{"kind":"main","name":"Main","sizes":["S"],"defaultSize":"S"}]}
        """)
        let issues = v.validate(bad).filter { $0.severity == .error }
        XCTAssertEqual(issues.filter { $0.field == "permissions" }.count, 3)
        XCTAssertTrue(issues.contains { $0.field == "entry" })
        var long = bad
        long.id = "com." + String(repeating: "a", count: 200)
        XCTAssertTrue(v.validate(long).contains { $0.field == "id" && $0.severity == .error })
    }

    func testNativeAndSecretWarnings() throws {
        let m = try manifest("""
        {"id":"com.example.n","name":"N","version":"1.0.0","runtime":"native","entry":"N.bundle",
         "settings":[{"key":"token","label":"Token","type":"secret","default":"abc"}],
         "widgets":[{"kind":"main","name":"Main","sizes":["S"],"defaultSize":"S"}]}
        """)
        let warnings = ManifestValidator(hostVersion: SemanticVersion(1)).validate(m).filter { $0.severity == .warning }
        XCTAssertTrue(warnings.contains { $0.field == "runtime" })
        XCTAssertTrue(warnings.contains { $0.field == "settings.token" })
    }

    func testHostPattern() {
        for ok in ["api.github.com", "*.example.com", "localhost", "127.0.0.1", "API.Example.COM", "a-b.c"] {
            XCTAssertTrue(HostPattern.isValid(ok), ok)
        }
        for bad in ["", "*", "*.", "https://a.com", "a.com/x", "a.com:80", "a..com", "-a.com", "a b.com", "a.*.com", "user@a.com", "a.com\\"] {
            XCTAssertFalse(HostPattern.isValid(bad), bad)
        }
    }

    func testOnlyDeclaredGrantsCount() throws {
        let m = try manifest("""
        {"id":"com.example.g","name":"G","version":"1.0.0","runtime":"web","entry":"i.html",
         "permissions":["notifications", {"network":["a.com"]}],
         "widgets":[{"kind":"main","name":"Main","sizes":["S"],"defaultSize":"S"}]}
        """)
        // runScript and the old host list were granted for an earlier version.
        let granted: Set<String> = ["notifications", "runScript", "network:a.com,b.com", "network:a.com"]
        XCTAssertEqual(ExtensionPolicy.declaredGrants(manifest: m, granted: granted), ["notifications", "network:a.com"])
        XCTAssertEqual(ExtensionPolicy.allowedHosts(manifest: m, granted: granted), ["a.com"])
        XCTAssertEqual(ExtensionPolicy.grants(manifest: m, granted: ["systemStats", "accessibility"], trustedBuiltin: false), .none)
    }

    // MARK: Content rules

    func testContentRulesHaveNoAlternation() throws {
        let json = try XCTUnwrap(WebContentRules.json(allowedHosts: ["api.example.com", "*.cdn.net"]))
        let rules = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
        let filters = rules.compactMap { ($0["trigger"] as? [String: Any])?["url-filter"] as? String }
        XCTAssertEqual(filters.count, 6)   // 2 block-all + 2 schemes × 2 hosts
        // WebKit's url-filter rejects `|`; a list that fails to compile must never be the result.
        XCTAssertFalse(filters.contains { $0.contains("|") })
        XCTAssertEqual((rules[0]["action"] as? [String: Any])?["type"] as? String, "block")

        // The filters must behave like the hosts they stand for (checked with NSRegularExpression,
        // a superset of WebKit's syntax for these patterns).
        func allowed(_ url: String) -> Bool {
            filters.dropFirst(2).contains { f in
                let re = try! NSRegularExpression(pattern: f, options: [.caseInsensitive])
                return re.firstMatch(in: url, range: NSRange(url.startIndex..., in: url)) != nil
            }
        }
        XCTAssertTrue(allowed("https://api.example.com/v1"))
        XCTAssertTrue(allowed("wss://api.example.com:8443/socket"))
        XCTAssertTrue(allowed("https://img.cdn.net/a.png"))
        XCTAssertTrue(allowed("https://cdn.net/a.png"))
        XCTAssertFalse(allowed("https://api.example.com.evil.net/"))
        XCTAssertFalse(allowed("https://api.example.com:x@evil.net/"))
        XCTAssertFalse(allowed("https://api.example.com@evil.net/"))
        XCTAssertFalse(allowed("https://evilcdn.net/"))
        XCTAssertFalse(allowed("https://apixexample.com/"))
        XCTAssertNil(WebContentRules.json(allowedHosts: ["evil.com/|.*"]))
        XCTAssertNotNil(WebContentRules.json(allowedHosts: []))
    }

    // MARK: Bridge

    func testBridgeMessageLimits() {
        let huge = String(repeating: "a", count: WebBridgeLimits.maxMessageBytes + 10)
        XCTAssertNil(WebBridgeMessage.parse(["type": "log", "message": huge]))
        let long = String(repeating: "b", count: 10_000)
        XCTAssertEqual(WebBridgeMessage.parse(["type": "log", "message": long]), .log(String(long.prefix(WebBridgeLimits.maxLogLength))))
        XCTAssertEqual(WebBridgeMessage.parse(["type": "setBadge", "value": "123456789012345678901"]),
                       .setBadge("1234567890123456", bundleID: nil))
        XCTAssertNil(WebBridgeMessage.parse(["type": "setBadge", "value": "1", "bundleID": String(repeating: "c", count: 300)]))
        XCTAssertNil(WebBridgeMessage.parse(["type": "openURL", "url": "https://a.com/" + long]))
        XCTAssertNil(WebBridgeMessage.parse(["type": "store", "key": String(repeating: "k", count: 200), "value": 1]))
        XCTAssertNil(WebBridgeMessage.parse(["type": "store", "key": "", "value": 1]))
        // Non-finite numbers can't be JSON-encoded, so the whole message is dropped.
        XCTAssertNil(WebBridgeMessage.parse(["type": "setProgress", "value": Double.nan, "bundleID": "com.a"]))
        XCTAssertEqual(WebBridgeMessage.parse(["type": "setProgress", "value": -3.0, "bundleID": "com.a"]), .setProgress(0, bundleID: "com.a"))
    }

    func testTokenBucket() {
        var b = TokenBucket(capacity: 3, perSecond: 1)
        let t0 = Date(timeIntervalSince1970: 1000)
        XCTAssertTrue(b.take(at: t0)); XCTAssertTrue(b.take(at: t0)); XCTAssertTrue(b.take(at: t0))
        XCTAssertFalse(b.take(at: t0))
        XCTAssertFalse(b.take(at: t0.addingTimeInterval(0.5)))
        XCTAssertTrue(b.take(at: t0.addingTimeInterval(1.6)))
        XCTAssertFalse(b.take(at: t0.addingTimeInterval(1.6)))
        XCTAssertTrue(b.take(at: t0.addingTimeInterval(100)))   // refills up to capacity only
        XCTAssertTrue(b.take(at: t0.addingTimeInterval(100)))
        XCTAssertTrue(b.take(at: t0.addingTimeInterval(100)))
        XCTAssertFalse(b.take(at: t0.addingTimeInterval(100)))
    }

    // MARK: Secrets

    func testSecretSplitAndMerge() throws {
        let m = try manifest("""
        {"id":"com.example.s","name":"S","version":"1.0.0","runtime":"web","entry":"i.html",
         "settings":[{"key":"token","label":"Token","type":"secret"},{"key":"city","label":"City","type":"text"},
                     {"key":"pw","label":"PW","type":"secret"}],
         "widgets":[{"kind":"main","name":"Main","sizes":["S"],"defaultSize":"S"}]}
        """)
        let keys = ExtensionSecrets.secretKeys(m)
        XCTAssertEqual(keys, ["token", "pw"])
        let split = ExtensionSecrets.split(["token": "s3cret", "city": "Oslo", "pw": ""], secretKeys: keys)
        XCTAssertEqual(split.plain, ["city": "Oslo"])
        XCTAssertEqual(split.store, ["token": "s3cret"])
        XCTAssertEqual(split.delete, ["pw"])
        // An absent secret is left alone.
        XCTAssertEqual(ExtensionSecrets.split(["city": "Rome"], secretKeys: keys), .init(plain: ["city": "Rome"], store: [:], delete: []))
        XCTAssertEqual(ExtensionSecrets.merged(["city": "Oslo"], secrets: ["token": "s3cret"]), ["city": "Oslo", "token": "s3cret"])
        XCTAssertEqual(ExtensionSecrets.redacted(["token": "s3cret", "city": "Oslo"], secretKeys: keys), ["token": "••••", "city": "Oslo"])

        let store = InMemorySecretStore()
        try store.setSecret("v", extensionID: "a", key: "k")
        XCTAssertEqual(store.secret(extensionID: "a", key: "k"), "v")
        try store.setSecret(nil, extensionID: "a", key: "k")
        XCTAssertNil(store.secret(extensionID: "a", key: "k"))
    }

    // MARK: Claude socket input

    func testClaudeInputIsBounded() throws {
        let longID = String(repeating: "s", count: ClaudeHookEvent.maxSessionIDLength + 1)
        XCTAssertThrowsError(try ClaudeHookEvent.parse(Data(#"{"hook_event_name":"Stop","session_id":"\#(longID)"}"#.utf8)))
        let longTitle = String(repeating: "t", count: 10_000)
        let e = try ClaudeHookEvent.parse(Data(#"{"hook_event_name":"Stop","session_id":"a","session_title":"\#(longTitle)"}"#.utf8))
        XCTAssertEqual(e.sessionTitle?.count, ClaudeHookEvent.maxFieldLength)

        var state = ClaudeSessionsState()
        state.maxSessions = 3
        let t0 = Date(timeIntervalSince1970: 0)
        for i in 0..<10 {
            state.apply(ClaudeHookEvent(kind: .sessionStart, sessionID: "s\(i)"), at: t0.addingTimeInterval(Double(i)))
        }
        XCTAssertEqual(state.sessions.count, 3)
        XCTAssertEqual(Set(state.sessions.keys), ["s7", "s8", "s9"])
    }

    // MARK: Settings import

    func testSettingsImportDropsGrantsAndRejectsJunk() throws {
        var settings = HarborSettings.makeDefault()
        settings.extensions["com.example.x"] = ExtensionUserState(grantedPermissions: ["runScript"], settings: ["a": 1])
        let data = try SettingsArchive.encode(settings)
        let back = try SettingsArchive.decode(data)
        XCTAssertEqual(back.extensions["com.example.x"]?.grantedPermissions, [])
        XCTAssertEqual(back.extensions["com.example.x"]?.settings, ["a": 1])
        XCTAssertEqual(try SettingsArchive.decode(data, keepExtensionGrants: true).extensions["com.example.x"]?.grantedPermissions, ["runScript"])
        XCTAssertThrowsError(try SettingsArchive.decode(Data(count: SettingsArchive.maxFileSize + 1)))
    }
}
