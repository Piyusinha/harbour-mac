import XCTest
@testable import HarborCore

/// Edge cases of the plug-in logic: manifest validation, permission coding,
/// script output parsing and the Claude session reducer.
final class ExtensionEdgeCaseTests: XCTestCase {
    // MARK: Manifest validation

    private func base(_ runtime: ExtensionRuntime = .script) -> ExtensionManifest {
        ExtensionManifest(id: "com.example.widget", name: "Widget", version: SemanticVersion(1), runtime: runtime,
                          entry: runtime == .builtin ? nil : "run.sh", permissions: runtime == .script ? [.runScript] : [],
                          widgets: [WidgetContribution(kind: "main", name: "Main")])
    }

    private func issues(_ m: ExtensionManifest, files: Set<String>? = nil, host: SemanticVersion = SemanticVersion(1)) -> [ManifestIssue] {
        ManifestValidator(hostVersion: host, availableFiles: files).validate(m)
    }

    func testBaseManifestIsClean() {
        XCTAssertEqual(issues(base()), [])
        XCTAssertEqual(issues(base(.builtin)), [])
    }

    func testIdentifierEdgeCases() {
        let valid = ["com.example", "io.a-b.c9", "A.b", "com.example.my-widget2"]
        let invalid = ["example", "1com.example", "com.-x", "com.example.", ".com.example", "com..example", "com.ex ample", "com.exämple", ""]
        for id in valid {
            var m = base(); m.id = id
            XCTAssertFalse(issues(m).contains { $0.field == "id" }, id)
        }
        for id in invalid {
            var m = base(); m.id = id
            XCTAssertTrue(issues(m).contains { $0.field == "id" && $0.severity == .error }, id)
        }
    }

    func testNameLengthBoundary() {
        var m = base()
        m.name = String(repeating: "a", count: 40)
        XCTAssertFalse(issues(m).contains { $0.field == "name" })
        m.name = String(repeating: "a", count: 41)
        XCTAssertEqual(issues(m).filter { $0.field == "name" }.map(\.severity), [.warning])
        m.name = "\t "
        XCTAssertTrue(ManifestValidator(hostVersion: SemanticVersion(1)).validate(m).contains { $0.field == "name" && $0.severity == .error })
    }

    func testWarningsAloneStayLoadable() {
        var m = base()
        m.name = String(repeating: "n", count: 60)
        m.permissions.append(.network(hosts: []))
        m.widgets[0].refreshInterval = 0.5
        let v = ManifestValidator(hostVersion: SemanticVersion(1))
        XCTAssertEqual(Set(v.validate(m).map(\.severity)), [.warning])
        XCTAssertTrue(v.isLoadable(m))
    }

    func testRefreshIntervalBoundaryAndScopedNetwork() {
        var m = base()
        m.widgets[0].refreshInterval = 1
        m.permissions.append(.network(hosts: ["api.example.com"]))
        XCTAssertEqual(issues(m), [])
    }

    func testMinimumHostVersionBoundary() {
        var m = base()
        m.minimumHarborVersion = SemanticVersion(1)
        XCTAssertEqual(issues(m), [])
        m.minimumHarborVersion = SemanticVersion(1, 0, 1)
        XCTAssertTrue(issues(m).contains { $0.field == "minHarborVersion" })
        // A release host satisfies a prerelease minimum of the same version.
        m.minimumHarborVersion = SemanticVersion(1, 0, 0, prerelease: "beta")
        XCTAssertEqual(issues(m), [])
    }

    func testEntryRules() {
        var m = base()
        m.entry = "/usr/bin/true"
        XCTAssertTrue(issues(m).contains { $0.field == "entry" })
        m.entry = "sub/../../x.sh"
        XCTAssertTrue(issues(m).contains { $0.field == "entry" })
        m.entry = ""
        XCTAssertTrue(issues(m).contains { $0.field == "entry" && $0.message.contains("required") })
        m.entry = nil
        XCTAssertTrue(issues(m).contains { $0.field == "entry" })
        m.entry = "bin/run.sh"
        XCTAssertEqual(issues(m, files: ["bin/run.sh"]), [])
        XCTAssertTrue(issues(m, files: ["run.sh"]).contains { $0.field == "entry" && $0.message.contains("not found") })
        XCTAssertEqual(issues(m, files: nil), [], "without a file list the entry isn't checked")
        var web = base(.web); web.entry = nil
        XCTAssertTrue(issues(web).contains { $0.message.contains("web") })
    }

    func testScriptNeedsRunScriptButOthersDoNot() {
        var m = base()
        m.permissions = []
        XCTAssertTrue(issues(m).contains { $0.field == "permissions" && $0.severity == .error })
        var web = base(.web); web.entry = "index.html"
        XCTAssertEqual(issues(web), [])
    }

    func testKindRulesAcrossWidgetsAndDockItems() {
        var m = base()
        m.widgets.append(WidgetContribution(kind: "bad kind", name: "B"))
        m.widgets.append(WidgetContribution(kind: "-dash", name: "C"))
        m.dockItems = [DockItemContribution(kind: "main", name: "Clash"), DockItemContribution(kind: "quick", name: "Q"),
                       DockItemContribution(kind: "quick", name: "Q2")]
        let fields = issues(m).map(\.field)
        XCTAssertTrue(fields.contains("widgets[1].kind"))
        XCTAssertTrue(fields.contains("widgets[2].kind"))
        XCTAssertTrue(fields.contains("dockItems[0].kind"), "dock item kinds share the namespace with widgets")
        XCTAssertFalse(fields.contains("dockItems[1].kind"))
        XCTAssertTrue(fields.contains("dockItems[2].kind"))
    }

    func testDockItemsAloneAreAContribution() {
        var m = base(.builtin)
        m.widgets = []
        m.dockItems = [DockItemContribution(kind: "go", name: "Go")]
        XCTAssertEqual(issues(m), [])
    }

    func testIssueDescription() {
        XCTAssertEqual(ManifestIssue(.error, "id", "bad").description, "error: id: bad")
    }

    // MARK: Permission coding

    private let everyPermission: [ExtensionPermission] = [
        .network(hosts: []), .network(hosts: ["a.com"]), .calendar, .reminders, .location, .mediaControl, .systemStats,
        .notifications, .clipboard, .runScript, .fileRead(paths: ["~/Notes", "/tmp"]), .fileRead(paths: []),
        .automation(bundleID: "com.apple.Music"), .localSocket(name: "claude"), .accessibility, .screenRecording,
    ]

    func testEveryPermissionRoundTripsIndividually() throws {
        for p in everyPermission {
            let data = try JSONEncoder().encode([p])
            XCTAssertEqual(try JSONDecoder().decode([ExtensionPermission].self, from: data), [p], "\(p)")
        }
    }

    func testSimplePermissionsEncodeAsBareStrings() throws {
        let data = try JSONEncoder().encode([ExtensionPermission.clipboard, .screenRecording])
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"["clipboard","screenRecording"]"#)
        let net = try JSONEncoder().encode([ExtensionPermission.network(hosts: [])])
        XCTAssertEqual(String(decoding: net, as: UTF8.self), #"[{"network":[]}]"#)
    }

    func testPermissionKeysAreUniqueAndOrderInsensitive() {
        let keys = everyPermission.map(\.key)
        XCTAssertEqual(Set(keys).count, keys.count)
        XCTAssertEqual(ExtensionPermission.network(hosts: []).key, "network:")
        XCTAssertEqual(ExtensionPermission.fileRead(paths: ["b", "a"]).key, "fileRead:a,b")
        XCTAssertEqual(ExtensionPermission.automation(bundleID: "x").description, "automation:x")
        for p in everyPermission {
            XCTAssertFalse(p.title.isEmpty)
            XCTAssertFalse(p.symbolName.isEmpty)
        }
    }

    func testGrantMatchesRegardlessOfHostOrder() {
        let m = ExtensionManifest(id: "com.a.b", name: "N", version: SemanticVersion(1), runtime: .builtin,
                                  permissions: [.network(hosts: ["b.com", "a.com"])], widgets: [WidgetContribution(kind: "w", name: "W")])
        let state = ExtensionUserState(grantedPermissions: [ExtensionPermission.network(hosts: ["a.com", "b.com"]).key])
        let r = ExtensionStatusResolver(validator: ManifestValidator(hostVersion: SemanticVersion(1)))
        XCTAssertEqual(r.missingPermissions(m, state: state), [])
        XCTAssertEqual(r.status(for: m, state: state), .enabled)
        let narrower = ExtensionUserState(grantedPermissions: [ExtensionPermission.network(hosts: ["a.com"]).key])
        XCTAssertEqual(r.missingPermissions(m, state: narrower).count, 1, "a grant for fewer hosts doesn't cover more")
    }

    func testPermissionDecodingRejectsBadShapes() {
        let bad = [#"[{"automation": 5}]"#, #"[{}]"#, #"[42]"#, #"["Calendar"]"#, #"[{"localSocket": ["a"]}]"#]
        for json in bad {
            XCTAssertThrowsError(try JSONDecoder().decode([ExtensionPermission].self, from: Data(json.utf8)), json)
        }
    }

    func testRiskOrdering() {
        let sorted = [ExtensionPermission.notifications, .accessibility, .calendar].sorted { $0.risk > $1.risk }
        XCTAssertEqual(sorted, [.accessibility, .calendar, .notifications])
        XCTAssertLessThan(ExtensionPermission.Risk.low, .medium)
    }

    // MARK: Script output parser

    func testJSONEdgeValues() throws {
        let out = try ScriptOutputParser.parse(#"{"value": 1.5, "badge": -3, "title": "T", "progress": -2, "color": "nope", "sfimage": "bolt", "items": [7, null, {"value": 2}]}"#)
        XCTAssertEqual(out.value, "1.5")
        XCTAssertEqual(out.badge, "-3")
        XCTAssertEqual(out.progress, 0)
        XCTAssertNil(out.color)
        XCTAssertEqual(out.symbol, "bolt")
        XCTAssertEqual(out.items, [ScriptWidgetOutput.Item(title: "", value: "2")], "numbers and nulls in items are dropped")
    }

    func testJSONEmptyObjectAndPhases() throws {
        let empty = try ScriptOutputParser.parse("{}")
        XCTAssertTrue(empty.isEmpty)
        let phase = try ScriptOutputParser.parse(#"{"empty": "Nothing playing", "error": "offline"}"#)
        XCTAssertEqual(phase.empty, "Nothing playing")
        XCTAssertEqual(phase.error, "offline")
        XCTAssertThrowsError(try ScriptOutputParser.parse(#"{"a": }"#))
    }

    func testItemsAreCappedAtFifty() throws {
        let items = (0..<80).map { "\"i\($0)\"" }.joined(separator: ",")
        XCTAssertEqual(try ScriptOutputParser.parse(#"{"items": [\#(items)]}"#).items.count, 50)
        let text = "T\n---\n" + (0..<80).map { "line \($0)" }.joined(separator: "\n")
        XCTAssertEqual(try ScriptOutputParser.parse(text).items.count, 50)
    }

    func testTopLevelArrayFallsBackToText() throws {
        XCTAssertEqual(try ScriptOutputParser.parse("[1, 2]").title, "[1, 2]")
    }

    func testOversizedAndNonUTF8Data() throws {
        var big = Data("big title\n".utf8)
        big.append(Data(repeating: UInt8(ascii: "x"), count: ScriptOutputParser.maxBytes * 2))
        XCTAssertEqual(try ScriptOutputParser.parse(big).title, "big title")
        // Invalid UTF-8 still yields text (Latin-1 on macOS, lossy UTF-8 elsewhere).
        XCTAssertTrue(try ScriptOutputParser.parse(Data([0x48, 0xE9, 0x0A])).title.hasPrefix("H"))
        XCTAssertThrowsError(try ScriptOutputParser.parse(Data()))
        // A multi-byte character cut in half by the size limit doesn't turn the whole output into Latin-1.
        var cut = Data("Café ☕️\n".utf8)
        cut.append(Data(repeating: UInt8(ascii: "y"), count: ScriptOutputParser.maxBytes - cut.count - 1))
        cut.append(Data("€".utf8))
        XCTAssertEqual(try ScriptOutputParser.parse(cut).title, "Café ☕️")
        XCTAssertEqual(ScriptOutputParser.decodeText(Data("ab€".utf8).dropLast(1)), "ab")
    }

    func testTextEdgeCases() throws {
        let crlf = try ScriptOutputParser.parse("Title | color=#30D158\r\nSub\r\n---\r\nA | value=1\r\n")
        XCTAssertEqual(crlf.title, "Title")
        XCTAssertEqual(crlf.subtitle, "Sub")
        XCTAssertEqual(crlf.items.map(\.value), ["1"])

        let bodyOnly = try ScriptOutputParser.parse("---\nA\nB")
        XCTAssertEqual(bodyOnly.title, "")
        XCTAssertEqual(bodyOnly.items.map(\.title), ["A", "B"])
        XCTAssertFalse(bodyOnly.isEmpty)

        let nested = try ScriptOutputParser.parse("T\n---\nTop\n--Child | value=1\n----Grandchild | value=2\n-- --Odd")
        XCTAssertEqual(nested.items.map(\.title), ["Top", "Child", "Grandchild", "Odd"])

        let third = try ScriptOutputParser.parse("One\nTwo\nThree")
        XCTAssertEqual(third.subtitle, "Two")
        XCTAssertTrue(third.items.isEmpty, "extra header lines are ignored")

        let percent = try ScriptOutputParser.parse("T | progress=150%")
        XCTAssertEqual(percent.progress, 1)
        XCTAssertNil(try ScriptOutputParser.parse("T | progress=lots").progress)
    }

    func testSplitParamsEdgeCases() {
        XCTAssertEqual(ScriptOutputParser.splitParams("A |").0, "A")
        XCTAssertEqual(ScriptOutputParser.splitParams("A |").1, [:])
        XCTAssertEqual(ScriptOutputParser.splitParams("No params").1, [:])
        let (title, p) = ScriptOutputParser.splitParams("a|b | value=1")
        XCTAssertEqual(title, "a")
        XCTAssertEqual(p["value"], "1", "the first bar separates the title; later bars are ignored")
    }

    func testParseParamsEdgeCases() {
        let p = ScriptOutputParser.parseParams("a=\tb=2  =skip c= d=\"unterminated value VALUE=x value=y")
        XCTAssertEqual(p["a"], "")
        XCTAssertEqual(p["b"], "2")
        XCTAssertEqual(p["c"], "")
        XCTAssertEqual(p["d"], "unterminated value VALUE=x value=y")
        XCTAssertNil(p[""])
        let dup = ScriptOutputParser.parseParams("Value=1 value=2")
        XCTAssertEqual(dup["value"], "2", "later duplicates win, keys are case-insensitive")
        XCTAssertEqual(ScriptOutputParser.parseParams(#"x='it\'s'"#)["x"], "it's")
        XCTAssertEqual(ScriptOutputParser.parseParams(""), [:])
    }

    func testParseNumber() {
        XCTAssertEqual(ScriptOutputParser.parseNumber("40%"), 0.4)
        XCTAssertEqual(ScriptOutputParser.parseNumber(" 1 "), 1)
        XCTAssertEqual(ScriptOutputParser.parseNumber("-0.5"), -0.5)
        XCTAssertNil(ScriptOutputParser.parseNumber("%"))
        XCTAssertNil(ScriptOutputParser.parseNumber("abc"))
        XCTAssertNil(ScriptOutputParser.parseNumber(""))
    }

    // MARK: Claude reducer

    private func ev(_ json: String) throws -> ClaudeHookEvent { try ClaudeHookEvent.parse(Data(json.utf8)) }
    private let t0 = Date(timeIntervalSince1970: 10_000)

    func testNotificationTypes() throws {
        var s = ClaudeSessionsState()
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"UserPromptSubmit"}"#), at: t0)
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"Notification","notification_type":"auth_success","message":"Signed in"}"#), at: t0 + 1)
        XCTAssertEqual(s.sessions["a"]?.state, .working, "non-blocking notifications keep the state")
        XCTAssertEqual(s.sessions["a"]?.lastMessage, "Signed in")
        for type in ClaudeSessionsState.blockingNotificationTypes.sorted() {
            s.apply(try ev(#"{"session_id":"a","hook_event_name":"UserPromptSubmit"}"#), at: t0 + 2)
            s.apply(try ev(#"{"session_id":"a","hook_event_name":"Notification","notification_type":"\#(type)"}"#), at: t0 + 3)
            XCTAssertEqual(s.sessions["a"]?.state, .waitingForInput, type)
        }
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"Notification","notification_type":"idle_prompt"}"#), at: t0 + 4)
        XCTAssertEqual(s.sessions["a"]?.state, .idle)
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"Notification"}"#), at: t0 + 5)
        XCTAssertEqual(s.sessions["a"]?.state, .idle, "a notification without a type changes nothing")
    }

    func testToolAndCompactTransitions() throws {
        var s = ClaudeSessionsState()
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"PreCompact"}"#), at: t0)
        XCTAssertEqual(s.sessions["a"]?.state, .working)
        XCTAssertEqual(s.sessions["a"]?.currentTool, "Compacting")
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"PreToolUse","tool_name":"Bash"}"#), at: t0 + 1)
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"PostToolUseFailure","tool_name":"Bash"}"#), at: t0 + 2)
        XCTAssertEqual(s.sessions["a"]?.state, .working)
        XCTAssertNil(s.sessions["a"]?.currentTool)
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"PreToolUse","tool_name":"Edit"}"#), at: t0 + 3)
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"StopFailure"}"#), at: t0 + 4)
        XCTAssertEqual(s.sessions["a"]?.state, .idle)
        XCTAssertNil(s.sessions["a"]?.currentTool)
    }

    func testPermissionRequestMessages() throws {
        var s = ClaudeSessionsState()
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"UserPromptSubmit","prompt":"hi"}"#), at: t0)
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"PermissionRequest"}"#), at: t0 + 1)
        XCTAssertEqual(s.sessions["a"]?.state, .waitingForInput)
        XCTAssertEqual(s.sessions["a"]?.lastMessage, "hi", "no tool name: the last message stays")
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"PermissionRequest","tool_name":"Write"}"#), at: t0 + 2)
        XCTAssertEqual(s.sessions["a"]?.lastMessage, "Wants to use Write")
    }

    func testSubagentsWhileWaitingAndAfterEnd() throws {
        var s = ClaudeSessionsState()
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"PermissionRequest","tool_name":"Bash"}"#), at: t0)
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"SubagentStart"}"#), at: t0 + 1)
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"SubagentStart"}"#), at: t0 + 2)
        XCTAssertEqual(s.sessions["a"]?.state, .waitingForInput, "a subagent doesn't hide that Claude needs you")
        XCTAssertEqual(s.sessions["a"]?.activeSubagents, 2)
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"SessionEnd","reason":"logout"}"#), at: t0 + 3)
        XCTAssertEqual(s.sessions["a"]?.activeSubagents, 0)
        XCTAssertEqual(s.sessions["a"]?.state, .ended)
        s.apply(try ev(#"{"session_id":"a","hook_event_name":"UserPromptSubmit"}"#), at: t0 + 4)
        XCTAssertEqual(s.sessions["a"]?.state, .working, "a resumed session comes back")
    }

    func testUnknownEventsCreateIdleSessionAndRefreshMetadata() throws {
        var s = ClaudeSessionsState()
        s.apply(try ev(#"{"session_id":"abcdefghij","hook_event_name":"Mystery"}"#), at: t0)
        let fresh = try XCTUnwrap(s.sessions["abcdefghij"])
        XCTAssertEqual(fresh.state, .idle)
        XCTAssertEqual(fresh.displayName, "Session abcdef")
        XCTAssertEqual(fresh.startedAt, t0)
        s.apply(try ev(#"{"session_id":"abcdefghij","hook_event_name":"Mystery","cwd":"/src/harbor","session_title":"Fix dock"}"#), at: t0 + 9)
        let updated = try XCTUnwrap(s.sessions["abcdefghij"])
        XCTAssertEqual(updated.cwd, "/src/harbor")
        XCTAssertEqual(updated.displayName, "Fix dock")
        XCTAssertEqual(updated.updatedAt, t0 + 9)
        XCTAssertEqual(updated.startedAt, t0)
        s.apply(try ev(#"{"session_id":"abcdefghij","hook_event_name":"Mystery","session_title":""}"#), at: t0 + 10)
        XCTAssertEqual(s.sessions["abcdefghij"]?.displayName, "harbor", "an empty title falls back to the folder")
    }

    func testTruncation() {
        let long = String(repeating: "x", count: 200)
        let cut = ClaudeSessionsState.truncate(long)
        XCTAssertEqual(cut.count, 140)
        XCTAssertTrue(cut.hasSuffix("…"))
        XCTAssertEqual(ClaudeSessionsState.truncate(String(repeating: "y", count: 140)).count, 140)
        XCTAssertEqual(ClaudeSessionsState.truncate("  a\nb  "), "a b")
    }

    func testPruneBoundariesAndOrderingTies() throws {
        var s = ClaudeSessionsState()
        s.apply(try ev(#"{"session_id":"old","hook_event_name":"Stop"}"#), at: t0)
        s.apply(try ev(#"{"session_id":"new","hook_event_name":"Stop"}"#), at: t0 + 5)
        XCTAssertEqual(s.ordered.map(\.id), ["new", "old"], "same state: most recent first")
        s.apply(try ev(#"{"session_id":"end","hook_event_name":"SessionEnd"}"#), at: t0)
        s.prune(at: t0 + s.endedRetention)
        XCTAssertNil(s.sessions["end"], "ended sessions go exactly at the retention age")
        XCTAssertNotNil(s.sessions["old"])
        s.prune(at: t0 + s.staleAfter)
        XCTAssertNil(s.sessions["old"])
        XCTAssertNotNil(s.sessions["new"])
    }

    func testParseEdgeCases() throws {
        XCTAssertThrowsError(try ev(#"{"session_id":"","hook_event_name":"Stop"}"#)) {
            XCTAssertEqual($0 as? ClaudeHookEvent.ParseError, .missingField("session_id"))
        }
        XCTAssertThrowsError(try ev(#"{"session_id":7,"hook_event_name":"Stop"}"#))
        XCTAssertThrowsError(try ev("not json"))
        XCTAssertEqual(try ev("{\"session_id\":\"a\",\"hook_event_name\":\"Stop\"}\r").kind, .stop)
        let names = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "PermissionRequest",
                     "Notification", "Stop", "StopFailure", "SubagentStart", "SubagentStop", "PreCompact", "SessionEnd"]
        for n in names {
            if case .other = ClaudeHookEvent.Kind(n) { XCTFail("\(n) should be a known event") }
        }
    }

    func testSplitLinesEdgeCases() {
        let none = ClaudeHookEvent.splitLines(Data("{\"a\":1}".utf8))
        XCTAssertTrue(none.lines.isEmpty)
        XCTAssertEqual(none.remainder, Data("{\"a\":1}".utf8))
        let crlf = ClaudeHookEvent.splitLines(Data("{\"a\":1}\r\n\r\n".utf8))
        XCTAssertEqual(crlf.lines.count, 1)
        XCTAssertTrue(crlf.remainder.isEmpty)
        let empty = ClaudeHookEvent.splitLines(Data())
        XCTAssertTrue(empty.lines.isEmpty && empty.remainder.isEmpty)
        // Works on a slice whose indices don't start at zero.
        let buffer = Data("xx{\"b\":2}\nrest".utf8)
        let slice = buffer[buffer.index(buffer.startIndex, offsetBy: 2)...]
        let split = ClaudeHookEvent.splitLines(slice)
        XCTAssertEqual(split.lines, [Data("{\"b\":2}".utf8)])
        XCTAssertEqual(split.remainder, Data("rest".utf8))
    }
}
