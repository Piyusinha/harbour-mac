import XCTest
@testable import HarborCore

/// Tap/drop hooks: manifest `actions`, command splitting, SwiftBar `bash=` actions,
/// tap precedence, drop arguments, web events, reload requests.
final class ExtensionInteractionTests: XCTestCase {
    private let validator = ManifestValidator(hostVersion: SemanticVersion(1), availableFiles: ["s.sh", "bin/tap.sh", "index.html", "W.bundle"])

    private func manifest(_ json: String) throws -> ExtensionManifest {
        try ExtensionManifest.decode(from: Data(json.utf8))
    }

    private func scriptManifest(actions: String) throws -> ExtensionManifest {
        try manifest("""
        {"id": "com.example.s", "name": "S", "version": "1.0.0", "entry": "s.sh", "permissions": ["runScript"],
         "widgets": [{"kind": "main", "name": "S", "sizes": ["S"], "defaultSize": "S"}], "actions": \(actions)}
        """)
    }

    // MARK: Manifest decoding

    func testActionsDecodeCommandsAndFlags() throws {
        let m = try scriptManifest(actions: #"{"onTap": "s.sh --tap", "onDrop": "bin/tap.sh", "refresh": false}"#)
        XCTAssertEqual(m.actions?.onTap, .command("s.sh --tap"))
        XCTAssertEqual(m.actions?.onDrop, .command("bin/tap.sh"))
        XCTAssertFalse(m.actions?.refreshesAfterHook ?? true)
        XCTAssertTrue(m.acceptsDrops)

        let web = try manifest("""
        {"id": "com.example.w", "name": "W", "version": "1.0.0", "entry": "index.html",
         "widgets": [{"kind": "main", "name": "W", "sizes": ["S"], "defaultSize": "S"}], "actions": {"onTap": true, "onDrop": false}}
        """)
        XCTAssertEqual(web.actions?.onTap, .handled)
        XCTAssertNil(web.actions?.onDrop)
        XCTAssertFalse(web.acceptsDrops)
        XCTAssertTrue(web.actions?.refreshesAfterHook ?? false)
    }

    func testActionsRejectWrongTypes() {
        XCTAssertThrowsError(try scriptManifest(actions: #"{"onTap": 3}"#))
    }

    func testActionsRoundTrip() throws {
        let m = try scriptManifest(actions: #"{"onTap": "s.sh --tap", "onDrop": "s.sh"}"#)
        let again = try ExtensionManifest.decode(from: JSONEncoder().encode(m))
        XCTAssertEqual(again.actions, m.actions)
        var web = m
        web.actions = ExtensionActions(onTap: .handled)
        XCTAssertEqual(try ExtensionManifest.decode(from: JSONEncoder().encode(web)).actions?.onTap, .handled)
    }

    func testManifestWithoutActionsIsUnchanged() throws {
        let m = try manifest(#"{"id": "com.example.x", "name": "X", "version": "1.0.0", "entry": "s.sh", "widgets": [{"kind": "k", "name": "K", "sizes": ["S"], "defaultSize": "S"}]}"#)
        XCTAssertNil(m.actions)
        XCTAssertFalse(m.acceptsDrops)
    }

    // MARK: Validation

    func testValidatorAcceptsGoodScriptActions() throws {
        let m = try scriptManifest(actions: #"{"onTap": "./s.sh --tap", "onDrop": "bin/tap.sh 'a b'"}"#)
        XCTAssertEqual(validator.validate(m).filter { $0.field.hasPrefix("actions") }, [])
    }

    func testValidatorRejectsBadScriptActions() throws {
        let cases: [(String, String)] = [
            (#"{"onTap": "missing.sh"}"#, "not found"),
            (#"{"onTap": "../escape.sh"}"#, "inside the extension folder"),
            (#"{"onTap": "/bin/rm -rf ~"}"#, "inside the extension folder"),
            (#"{"onTap": "s.sh 'open"}"#, "never closed"),
            (#"{"onTap": "   "}"#, "empty"),
            (#"{"onDrop": true}"#, "give a command"),
        ]
        for (json, needle) in cases {
            let issues = validator.validate(try scriptManifest(actions: json)).filter { $0.field.hasPrefix("actions") }
            XCTAssertEqual(issues.count, 1, json)
            XCTAssertEqual(issues.first?.severity, .error, json)
            XCTAssertTrue(issues.first?.message.contains(needle) == true, "\(json): \(issues)")
        }
    }

    func testValidatorRejectsCommandsForWebAndNative() throws {
        let web = try manifest("""
        {"id": "com.example.w", "name": "W", "version": "1.0.0", "entry": "index.html",
         "widgets": [{"kind": "main", "name": "W", "sizes": ["S"], "defaultSize": "S"}], "actions": {"onTap": "x.sh"}}
        """)
        XCTAssertTrue(validator.validate(web).contains { $0.field == "actions.onTap" && $0.severity == .error })
        let native = try manifest("""
        {"id": "com.example.n", "name": "N", "version": "1.0.0", "entry": "W.bundle", "runtime": "native",
         "widgets": [{"kind": "main", "name": "N", "sizes": ["S"], "defaultSize": "S"}], "actions": {"onTap": true, "onDrop": true}}
        """)
        XCTAssertFalse(validator.validate(native).contains { $0.field.hasPrefix("actions") })
    }

    // MARK: Command lines (no shell)

    func testCommandSplitting() throws {
        XCTAssertEqual(try ExtensionCommandLine.split("a.sh --tap"), ["a.sh", "--tap"])
        XCTAssertEqual(try ExtensionCommandLine.split("  a.sh   'b c'  \"d \\\"e\\\"\" f\\ g "), ["a.sh", "b c", "d \"e\"", "f g"])
        XCTAssertEqual(try ExtensionCommandLine.split("a.sh ''"), ["a.sh", ""])
        // Shell syntax is just text: no expansion, no command separators.
        XCTAssertEqual(try ExtensionCommandLine.split("a.sh $HOME; rm -rf * | x && `y`"),
                       ["a.sh", "$HOME;", "rm", "-rf", "*", "|", "x", "&&", "`y`"])
        XCTAssertEqual(try ExtensionCommandLine.split(#"a.sh "x\ny""#), ["a.sh", #"x\ny"#])
        XCTAssertThrowsError(try ExtensionCommandLine.split("a.sh \"open")) { XCTAssertEqual($0 as? ExtensionCommandLine.ParseError, .unterminatedQuote) }
        XCTAssertThrowsError(try ExtensionCommandLine.split("a.sh \\")) { XCTAssertEqual($0 as? ExtensionCommandLine.ParseError, .trailingBackslash) }
        XCTAssertThrowsError(try ExtensionCommandLine.split("")) { XCTAssertEqual($0 as? ExtensionCommandLine.ParseError, .empty) }
        XCTAssertThrowsError(try ExtensionCommandLine.split("a\0b")) { XCTAssertEqual($0 as? ExtensionCommandLine.ParseError, .invalidCharacter) }
    }

    func testRelativeProgram() {
        XCTAssertEqual(ExtensionCommandLine.relativeProgram("./a.sh"), "a.sh")
        XCTAssertEqual(ExtensionCommandLine.relativeProgram("bin/a.sh"), "bin/a.sh")
        for bad in ["/bin/sh", "~/x.sh", "../x.sh", "bin/../../x", "a//b", "bin/", "a\\b", ""] {
            XCTAssertNil(ExtensionCommandLine.relativeProgram(bad), bad)
        }
    }

    // MARK: Output actions (SwiftBar bash=)

    func testSwiftBarBashParams() throws {
        let out = try ScriptOutputParser.parse("""
        Build | bash=./build.sh param2=two param1="one 1" param10=ten terminal=false refresh=true
        ---
        Open | bash=/usr/bin/open param1=/Applications
        Bad | bash=../../evil.sh
        Shell | shell=run.sh
        Plain | href=https://example.com
        """)
        XCTAssertEqual(out.action, ScriptOutputAction(program: "build.sh", arguments: ["one 1", "two", "ten"], refresh: true))
        XCTAssertEqual(out.items[0].action, ScriptOutputAction(program: "/usr/bin/open", arguments: ["/Applications"]))
        XCTAssertNil(out.items[1].action)
        XCTAssertEqual(out.items[2].action?.program, "run.sh")
        XCTAssertNil(out.items[3].action)
        XCTAssertEqual(out.items[3].href, "https://example.com")
    }

    func testJSONBashAction() throws {
        let out = try ScriptOutputParser.parse("""
        {"title": "T", "bash": "toggle.sh", "params": ["on", 2], "refresh": true,
         "items": [{"title": "a", "bash": "a.sh", "param2": "y", "param1": "x"}, {"title": "b", "bash": "~/x"}]}
        """)
        XCTAssertEqual(out.action, ScriptOutputAction(program: "toggle.sh", arguments: ["on", "2"], refresh: true))
        XCTAssertEqual(out.items[0].action, ScriptOutputAction(program: "a.sh", arguments: ["x", "y"]))
        XCTAssertNil(out.items[1].action)
    }

    // MARK: Tap and drop resolution

    func testTapPrecedence() throws {
        let actions = ExtensionActions(onTap: .command("s.sh --tap 'x y'"))
        let manifestTap = ScriptTapResolution.run(ScriptInvocation(program: "s.sh", arguments: ["--tap", "x y"], event: .tap, refreshAfter: true))
        XCTAssertEqual(ScriptInteraction.tap(output: nil, actions: actions), manifestTap)
        XCTAssertEqual(ScriptInteraction.tap(output: nil, actions: nil), .none)

        var out = ScriptWidgetOutput(title: "T", href: "https://a.example")
        out.items = [.init(title: "i0", action: ScriptOutputAction(program: "i.sh", arguments: ["0"])),
                     .init(title: "i1", href: "https://i1.example"),
                     .init(title: "i2")]
        XCTAssertEqual(ScriptInteraction.tap(output: out, actions: actions), .openURL("https://a.example"))
        XCTAssertEqual(ScriptInteraction.tap(output: out, itemIndex: 0, actions: actions),
                       .run(ScriptInvocation(program: "i.sh", arguments: ["0"], event: .tap, refreshAfter: false)))
        XCTAssertEqual(ScriptInteraction.tap(output: out, itemIndex: 1, actions: actions), .openURL("https://i1.example"))
        // A plain line falls back to the widget.
        XCTAssertEqual(ScriptInteraction.tap(output: out, itemIndex: 2, actions: actions), .openURL("https://a.example"))
        XCTAssertEqual(ScriptInteraction.tap(output: out, itemIndex: 99, actions: actions), .openURL("https://a.example"))
        out.action = ScriptOutputAction(program: "w.sh", refresh: true)
        XCTAssertEqual(ScriptInteraction.tap(output: out, actions: actions),
                       .run(ScriptInvocation(program: "w.sh", arguments: [], event: .tap, refreshAfter: true)))
        out.action = nil; out.href = nil
        XCTAssertEqual(ScriptInteraction.tap(output: out, itemIndex: 2, actions: actions), manifestTap)
    }

    func testDropAppendsPathsAsArguments() {
        let actions = ExtensionActions(onDrop: .command("s.sh --drop"), refresh: false)
        let inv = ScriptInteraction.drop(paths: ["/Users/me/a b.txt", "relative.txt", "/tmp/$(rm -rf ~)", "/x\0y"], actions: actions)
        XCTAssertEqual(inv?.program, "s.sh")
        XCTAssertEqual(inv?.arguments, ["--drop", "/Users/me/a b.txt", "/tmp/$(rm -rf ~)"])
        XCTAssertEqual(inv?.event, .drop)
        XCTAssertEqual(inv?.refreshAfter, false)
        XCTAssertEqual(inv?.environment["HARBOR_EVENT"], "drop")
        XCTAssertNil(ScriptInteraction.drop(paths: ["/a"], actions: ExtensionActions(onTap: .command("s.sh"))))
        XCTAssertNil(ScriptInteraction.drop(paths: [], actions: actions))
        XCTAssertNil(ScriptInteraction.drop(paths: ["/a"], actions: ExtensionActions(onDrop: .handled)))
        let many = (0..<1000).map { "/f\($0)" }
        XCTAssertEqual(ScriptInteraction.drop(paths: many, actions: actions)?.arguments.count, 1 + ScriptInteraction.maxDroppedFiles)
    }

    func testInvocationExecutableURLStaysInFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hooks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let inside = ScriptInvocation(program: "s.sh", arguments: [], event: .tap, refreshAfter: true)
        XCTAssertEqual(inside.executableURL(folder: folder)?.lastPathComponent, "s.sh")
        XCTAssertNil(ScriptInvocation(program: "../s.sh", arguments: [], event: .tap, refreshAfter: true).executableURL(folder: folder))
        XCTAssertEqual(ScriptInvocation(program: "/usr/bin/open", arguments: [], event: .tap, refreshAfter: true).executableURL(folder: folder)?.path,
                       "/usr/bin/open")
    }

    // MARK: Web events

    func testWebEventPayloads() {
        XCTAssertEqual(WebBridgeEvent.tap.payload["type"], .string("tap"))
        let drop = WebBridgeEvent.drop(paths: ["/a/b.txt", "nope", "/c d/e.png"]).payload
        XCTAssertEqual(drop["type"], .string("drop"))
        XCTAssertEqual(drop["paths"], .array([.string("/a/b.txt"), .string("/c d/e.png")]))
        XCTAssertEqual(drop["names"], .array([.string("b.txt"), .string("e.png")]))
    }

    // MARK: Reload requests (harbor reload)

    func testReloadRequestParsing() {
        XCTAssertEqual(ExtensionReloadRequest(object: "com.example.x"), .extensionID("com.example.x"))
        XCTAssertEqual(ExtensionReloadRequest(object: " * "), .all)
        XCTAssertEqual(ExtensionReloadRequest.all.object, "*")
        for bad in [nil, "", "nodots", "com.example/x", "com.example.x;rm", String(repeating: "a.", count: 100)] {
            XCTAssertNil(ExtensionReloadRequest(object: bad), bad ?? "nil")
        }
    }
}
