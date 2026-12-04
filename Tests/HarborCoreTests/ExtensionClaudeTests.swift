import XCTest
@testable import HarborCore

final class ExtensionClaudeTests: XCTestCase {
    private func event(_ json: String) throws -> ClaudeHookEvent { try ClaudeHookEvent.parse(Data(json.utf8)) }

    func testParseCommonFields() throws {
        let e = try event(#"{"session_id":"abc","cwd":"/Users/me/harbor","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"ls"}}"#)
        XCTAssertEqual(e.kind, .preToolUse)
        XCTAssertEqual(e.sessionID, "abc")
        XCTAssertEqual(e.toolName, "Bash")
        XCTAssertEqual(e.raw["tool_input"]?["command"]?.stringValue, "ls")
    }

    func testParseErrors() {
        XCTAssertThrowsError(try event("[]")) { XCTAssertEqual($0 as? ClaudeHookEvent.ParseError, .notJSONObject) }
        XCTAssertThrowsError(try event(#"{"session_id":"a"}"#)) { XCTAssertEqual($0 as? ClaudeHookEvent.ParseError, .missingField("hook_event_name")) }
        XCTAssertThrowsError(try event(#"{"hook_event_name":"Stop"}"#)) { XCTAssertEqual($0 as? ClaudeHookEvent.ParseError, .missingField("session_id")) }
    }

    func testUnknownEventTolerated() throws {
        XCTAssertEqual(try event(#"{"session_id":"a","hook_event_name":"FutureThing"}"#).kind, .other("FutureThing"))
    }

    func testLifecycle() throws {
        var s = ClaudeSessionsState()
        let t0 = Date(timeIntervalSince1970: 1000)
        s.apply(try event(#"{"session_id":"a","cwd":"/p/harbor","hook_event_name":"SessionStart","source":"startup"}"#), at: t0)
        XCTAssertEqual(s.sessions["a"]?.state, .idle)
        XCTAssertEqual(s.sessions["a"]?.displayName, "harbor")
        s.apply(try event(#"{"session_id":"a","hook_event_name":"UserPromptSubmit","prompt":"fix the bug"}"#), at: t0 + 1)
        XCTAssertEqual(s.sessions["a"]?.state, .working)
        XCTAssertEqual(s.sessions["a"]?.lastMessage, "fix the bug")
        s.apply(try event(#"{"session_id":"a","hook_event_name":"PreToolUse","tool_name":"Edit"}"#), at: t0 + 2)
        XCTAssertEqual(s.sessions["a"]?.currentTool, "Edit")
        s.apply(try event(#"{"session_id":"a","hook_event_name":"Notification","notification_type":"permission_prompt","message":"Claude needs your permission"}"#), at: t0 + 3)
        XCTAssertEqual(s.sessions["a"]?.state, .waitingForInput)
        XCTAssertEqual(s.waitingCount, 1)
        s.apply(try event(#"{"session_id":"a","hook_event_name":"PostToolUse","tool_name":"Edit"}"#), at: t0 + 4)
        XCTAssertEqual(s.sessions["a"]?.state, .working)
        XCTAssertNil(s.sessions["a"]?.currentTool)
        s.apply(try event(#"{"session_id":"a","hook_event_name":"Stop","last_assistant_message":"Done.\nAll tests pass"}"#), at: t0 + 5)
        XCTAssertEqual(s.sessions["a"]?.state, .idle)
        XCTAssertEqual(s.sessions["a"]?.lastMessage, "Done. All tests pass")
        s.apply(try event(#"{"session_id":"a","hook_event_name":"SessionEnd","reason":"other"}"#), at: t0 + 6)
        XCTAssertEqual(s.sessions["a"]?.state, .ended)
        s.prune(at: t0 + 6 + 60)
        XCTAssertNotNil(s.sessions["a"])
        s.prune(at: t0 + 6 + 121)
        XCTAssertNil(s.sessions["a"])
    }

    func testOrderingAndSubagents() throws {
        var s = ClaudeSessionsState()
        let t = Date(timeIntervalSince1970: 0)
        s.apply(try event(#"{"session_id":"idle","hook_event_name":"Stop"}"#), at: t + 10)
        s.apply(try event(#"{"session_id":"work","hook_event_name":"SubagentStart","agent_type":"Explore"}"#), at: t + 5)
        s.apply(try event(#"{"session_id":"wait","hook_event_name":"PermissionRequest","tool_name":"Bash"}"#), at: t)
        XCTAssertEqual(s.ordered.map(\.id), ["wait", "work", "idle"])
        XCTAssertEqual(s.sessions["work"]?.activeSubagents, 1)
        s.apply(try event(#"{"session_id":"work","hook_event_name":"SubagentStop"}"#), at: t + 6)
        s.apply(try event(#"{"session_id":"work","hook_event_name":"SubagentStop"}"#), at: t + 7)
        XCTAssertEqual(s.sessions["work"]?.activeSubagents, 0)
        XCTAssertEqual(s.workingCount, 1)
    }

    func testStalePrune() throws {
        var s = ClaudeSessionsState()
        s.apply(try event(#"{"session_id":"x","hook_event_name":"UserPromptSubmit"}"#), at: Date(timeIntervalSince1970: 0))
        s.prune(at: Date(timeIntervalSince1970: 6 * 3600 + 1))
        XCTAssertTrue(s.sessions.isEmpty)
    }

    func testSplitLines() {
        let (lines, rest) = ClaudeHookEvent.splitLines(Data("{\"a\":1}\n\n  \n{\"b\":2}\n{\"c\"".utf8))
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(String(data: rest, encoding: .utf8), "{\"c\"")
    }
}
