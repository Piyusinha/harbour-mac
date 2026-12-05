import XCTest
@testable import HarborCore

final class AgentHandlerTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func event(_ json: [String: Any]) throws -> ClaudeHookEvent {
        try ClaudeHookEvent.parse(JSONSerialization.data(withJSONObject: json))
    }

    private func decision(_ data: Data) throws -> [String: Any] {
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let out = try XCTUnwrap(root["hookSpecificOutput"] as? [String: Any])
        XCTAssertEqual(out["hookEventName"] as? String, "PermissionRequest")
        return try XCTUnwrap(out["decision"] as? [String: Any])
    }

    func testAllowAndDenyMatchTheHookSchema() throws {
        XCTAssertEqual(try decision(AgentReply.allow())["behavior"] as? String, "allow")
        let deny = try decision(AgentReply.deny(message: "no"))
        XCTAssertEqual(deny["behavior"] as? String, "deny")
        XCTAssertEqual(deny["message"] as? String, "no")
    }

    func testPermissionRequestBecomesPendingWithSummary() throws {
        var state = ClaudeSessionsState()
        state.apply(try event(["hook_event_name": "PermissionRequest", "session_id": "s1", "cwd": "/w/app", "tool_name": "Bash",
                               "tool_input": ["command": "npm test", "description": "Run tests"],
                               "harbor_agent": "codex", "harbor_request_id": "r1", "harbor_terminal": "com.mitchellh.ghostty"]), at: now)
        let s = try XCTUnwrap(state.sessions["s1"])
        XCTAssertEqual(s.agent, .codex)
        XCTAssertEqual(s.state, .waitingForInput)
        XCTAssertEqual(s.terminalBundleID, "com.mitchellh.ghostty")
        XCTAssertEqual(s.pending?.requestID, "r1")
        XCTAssertEqual(s.pending?.summary, "npm test")
        XCTAssertEqual(state.pendingRequests.count, 1)
    }

    func testWithoutRequestIDNothingIsAnswerable() throws {
        var state = ClaudeSessionsState()
        state.apply(try event(["hook_event_name": "PermissionRequest", "session_id": "s1", "tool_name": "Bash"]), at: now)
        XCTAssertEqual(state.sessions["s1"]?.state, .waitingForInput)
        XCTAssertNil(state.sessions["s1"]?.pending)
    }

    func testAnsweredInTerminalClearsPending() throws {
        var state = ClaudeSessionsState()
        state.apply(try event(["hook_event_name": "PermissionRequest", "session_id": "s1", "tool_name": "Bash", "harbor_request_id": "r1"]), at: now)
        state.apply(try event(["hook_event_name": "Notification", "session_id": "s1", "notification_type": "permission_prompt"]), at: now)
        XCTAssertNotNil(state.sessions["s1"]?.pending, "the prompt notification doesn't answer it")
        state.apply(try event(["hook_event_name": "PostToolUse", "session_id": "s1", "tool_name": "Bash"]), at: now)
        XCTAssertNil(state.sessions["s1"]?.pending)
    }

    func testResolveAndExpire() throws {
        var state = ClaudeSessionsState()
        state.apply(try event(["hook_event_name": "PermissionRequest", "session_id": "s1", "tool_name": "Bash", "harbor_request_id": "r1"]), at: now)
        state.resolve(requestID: "r1", at: now)
        XCTAssertNil(state.sessions["s1"]?.pending)
        XCTAssertEqual(state.sessions["s1"]?.state, .working)
        state.apply(try event(["hook_event_name": "PermissionRequest", "session_id": "s1", "tool_name": "Bash", "harbor_request_id": "r2"]), at: now)
        state.expire(requestID: "r2")
        XCTAssertNil(state.sessions["s1"]?.pending)
        XCTAssertEqual(state.sessions["s1"]?.state, .waitingForInput, "still waiting, in the terminal")
    }

    func testAskUserQuestionParsesAndAnswersWithLabels() throws {
        var state = ClaudeSessionsState()
        let questions: [[String: Any]] = [
            ["question": "Which database?", "header": "DB", "multiSelect": false,
             "options": [["label": "Postgres", "description": "Relational"], ["label": "SQLite"]]],
            ["question": "Which extras?", "multiSelect": true, "options": [["label": "Auth"], ["label": "Billing"], ["label": "Admin"]]],
        ]
        state.apply(try event(["hook_event_name": "PermissionRequest", "session_id": "s1", "tool_name": "AskUserQuestion",
                               "tool_input": ["questions": questions], "harbor_request_id": "q1"]), at: now)
        let request = try XCTUnwrap(state.sessions["s1"]?.pending)
        XCTAssertTrue(request.isQuestion)
        XCTAssertEqual(request.questions.map(\.question), ["Which database?", "Which extras?"])
        XCTAssertEqual(request.questions[0].options.map(\.label), ["Postgres", "SQLite"])
        XCTAssertEqual(request.questions[0].options[0].detail, "Relational")
        XCTAssertTrue(request.questions[1].multiSelect)

        let d = try decision(AgentReply.answer(request, answers: ["Which database?": ["SQLite"], "Which extras?": ["Auth", "Admin"]]))
        XCTAssertEqual(d["behavior"] as? String, "allow")
        let input = try XCTUnwrap(d["updatedInput"] as? [String: Any])
        XCTAssertEqual((input["questions"] as? [Any])?.count, 2, "the original questions are echoed back")
        let answers = try XCTUnwrap(input["answers"] as? [String: String])
        XCTAssertEqual(answers["Which database?"], "SQLite")
        XCTAssertEqual(answers["Which extras?"], "Auth, Admin")
    }

    func testOnlyClaudeTakesAnswersToQuestions() {
        XCTAssertTrue(AgentKind.claude.canAnswerQuestions)
        XCTAssertFalse(AgentKind.codex.canAnswerQuestions)
        XCTAssertEqual(AgentKind(tag: nil), .claude, "events from the older hook script are Claude's")
        XCTAssertEqual(AgentKind(tag: "codex"), .codex)
    }
}

final class AuditFixTests: XCTestCase {
    func testDividersCanBeHidden() {
        let layout = DockLayout(rowMode: .one, apps: [.app("a", "A"), .divider, .trash], widgets: [.widget("w", "k", .small)])
        let shown = DockLayoutEngine().rows(for: layout, running: [])[0]
        XCTAssertTrue(shown.contains { $0.item.content.isDivider })
        let hidden = DockLayoutEngine().rows(for: layout, running: [], showDividers: false)[0]
        XCTAssertFalse(hidden.contains { $0.item.content.isDivider })
        XCTAssertTrue(hidden.contains { $0.item.content.isWidget })
    }

    func testWebDockItemsWarn() {
        let m = ExtensionManifest(id: "com.example.web", name: "Web", version: SemanticVersion(1, 0, 0), runtime: .web,
                                  dockItems: [DockItemContribution(kind: "tile", name: "Tile", symbolName: "star")])
        XCTAssertTrue(ManifestValidator(hostVersion: SemanticVersion(1, 0, 0)).validate(m).contains { $0.field == "dockItems" })
    }
}

final class FriendlyNameTests: XCTestCase {
    func testBuiltinWidgetsUseRealNames() {
        XCTAssertEqual(DockItem.widget(BuiltinWidget.extensionID, "music.nowPlaying", .large).displayName, "Now Playing")
        XCTAssertEqual(DockItem.widget(BuiltinWidget.extensionID, "system.stats", .medium).displayName, "System Stats")
        XCTAssertEqual(DockItem.widget("harbor.claude-status", "sessions", .small).displayName, "Agents")
    }

    func testUnknownKindsBecomeReadable() {
        XCTAssertEqual(WidgetNames.readable("weather.current"), "Weather Current")
        XCTAssertEqual(WidgetNames.readable("nowPlaying"), "Now Playing")
        XCTAssertEqual(WidgetNames.readable("cpu_usage-graph"), "Cpu Usage Graph")
    }
}

final class SystemDockEdgeTests: XCTestCase {
    func testRestoreBringsBackTheOriginalEdge() {
        let s = SystemDockSnapshot(autohide: false, autohideDelay: nil, orientation: "right", orientationSaved: true)
        XCTAssertTrue(SystemDockDefaults.restoreCommands(to: s).contains(["write", "com.apple.dock", "orientation", "-string", "right"]))
        let absent = SystemDockSnapshot(autohide: false, autohideDelay: nil, orientation: nil, orientationSaved: true)
        XCTAssertTrue(SystemDockDefaults.restoreCommands(to: absent).contains(["delete", "com.apple.dock", "orientation"]))
    }

    func testOlderSnapshotsLeaveTheEdgeAlone() throws {
        // Saved before Harbor tracked the edge: no orientation keys at all.
        let old = try JSONDecoder().decode(SystemDockSnapshot.self, from: Data(#"{"autohide":true,"autohideDelay":0.2}"#.utf8))
        XCTAssertNil(old.orientationSaved)
        XCTAssertFalse(SystemDockDefaults.restoreCommands(to: old).contains { $0.contains("orientation") })
    }

    func testEdgesMatchHarbor() {
        XCTAssertEqual(SystemDockDefaults.orientation(for: .bottom), "bottom")
        XCTAssertEqual(SystemDockDefaults.orientation(for: .left), "left")
        XCTAssertEqual(SystemDockDefaults.alignCommand(to: .right), ["write", "com.apple.dock", "orientation", "-string", "right"])
    }
}
