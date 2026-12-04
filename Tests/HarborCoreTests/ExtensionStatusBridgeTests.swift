import XCTest
@testable import HarborCore

/// Status pills from script output (`"status"`) and the web bridge (`harbor.setStatus`).
final class ExtensionStatusBridgeTests: XCTestCase {
    // MARK: Script JSON

    func testScriptStatusObject() throws {
        let out = try ScriptOutputParser.parse(#"{"title": "Export", "status": {"app": "com.apple.FinalCut", "text": "Exporting · 42 %", "tone": "accent", "symbol": "film"}}"#)
        XCTAssertEqual(out.statuses, [ScriptStatusUpdate(bundleID: "com.apple.FinalCut",
                                                         status: AppStatus(text: "Exporting · 42 %", tone: .accent, symbolName: "film"))])
    }

    func testScriptStatusArrayAndAliases() throws {
        let out = try ScriptOutputParser.parse(#"""
        {"title": "Build", "status": [
          {"bundleID": "com.apple.dt.Xcode", "symbol": "checkmark", "tone": "success"},
          {"bundle_id": "com.apple.Terminal", "text": "Running"},
          {"text": "no app, dropped"}
        ]}
        """#)
        XCTAssertEqual(out.statuses.map(\.bundleID), ["com.apple.dt.Xcode", "com.apple.Terminal"])
        XCTAssertEqual(out.statuses[0].status?.isChip, true)
        XCTAssertEqual(out.statuses[1].status?.tone, .neutral)
    }

    func testScriptStatusClears() throws {
        let out = try ScriptOutputParser.parse(#"""
        {"title": "x", "status": [{"app": "a.one", "text": ""}, {"app": "a.two", "text": "Hi", "clear": true}, {"app": "a.three", "text": "  "}]}
        """#)
        XCTAssertEqual(out.statuses.count, 3)
        XCTAssertTrue(out.statuses.allSatisfy { $0.status == nil })
    }

    func testScriptStatusUnknownToneAndLongText() throws {
        let out = try ScriptOutputParser.parse(#"{"title": "x", "status": {"app": "a.b", "text": "A very long status line that keeps going on", "tone": "rainbow"}}"#)
        let status = try XCTUnwrap(out.statuses.first?.status)
        XCTAssertEqual(status.tone, .neutral)
        XCTAssertLessThanOrEqual(status.text.count, AppStatus.maxLength)
        XCTAssertTrue(status.text.hasSuffix("…"))
    }

    func testScriptStatusDuplicatesLastWinsAndCap() throws {
        let entries = (0..<20).map { #"{"app": "app.\#($0)", "text": "n\#($0)"}"# }.joined(separator: ",")
        let out = try ScriptOutputParser.parse(#"{"title": "x", "status": [{"app": "dup", "text": "first"}, {"app": "dup", "text": "second"}, \#(entries)]}"#)
        XCTAssertEqual(out.statuses.count, ScriptStatusUpdate.maxPerOutput)
        XCTAssertEqual(out.statuses.first, ScriptStatusUpdate(bundleID: "dup", status: AppStatus(text: "second")))
    }

    func testScriptStatusAbsentOrMalformed() throws {
        XCTAssertEqual(try ScriptOutputParser.parse(#"{"title": "x"}"#).statuses, [])
        XCTAssertEqual(try ScriptOutputParser.parse(#"{"title": "x", "status": "Exporting"}"#).statuses, [])
        XCTAssertEqual(try ScriptOutputParser.parse(#"{"title": "x", "status": 3}"#).statuses, [])
        XCTAssertEqual(ScriptOutputParser.parseText("Title | status=x").statuses, [])
    }

    func testStatusDoesNotMakeOutputNonEmpty() throws {
        let out = try ScriptOutputParser.parse(#"{"status": {"app": "a.b", "text": "Hi"}}"#)
        XCTAssertTrue(out.isEmpty)
        XCTAssertEqual(out.statuses.count, 1)
    }

    // MARK: Web bridge

    func testWebSetStatusString() {
        XCTAssertEqual(WebBridgeMessage.parse(["type": "setStatus", "value": "Exporting", "bundleID": "com.apple.FinalCut"]),
                       .setStatus(AppStatus(text: "Exporting"), bundleID: "com.apple.FinalCut"))
    }

    func testWebSetStatusObject() {
        let body: [String: Any] = ["type": "setStatus", "bundleID": "com.apple.dt.Xcode",
                                   "value": ["text": "", "symbol": "xmark", "tone": "critical"]]
        XCTAssertEqual(WebBridgeMessage.parse(body), .setStatus(AppStatus(text: "", tone: .critical, symbolName: "xmark"), bundleID: "com.apple.dt.Xcode"))
    }

    func testWebSetStatusClear() {
        XCTAssertEqual(WebBridgeMessage.parse(["type": "setStatus", "value": NSNull(), "bundleID": "a.b"]), .setStatus(nil, bundleID: "a.b"))
        XCTAssertEqual(WebBridgeMessage.parse(["type": "setStatus", "bundleID": "a.b"]), .setStatus(nil, bundleID: "a.b"))
        XCTAssertEqual(WebBridgeMessage.parse(["type": "setStatus", "value": "   ", "bundleID": "a.b"]), .setStatus(nil, bundleID: "a.b"))
    }

    func testWebSetStatusNeedsBundleID() {
        XCTAssertNil(WebBridgeMessage.parse(["type": "setStatus", "value": "Hi"]))
        XCTAssertNil(WebBridgeMessage.parse(["type": "setStatus", "value": "Hi", "bundleID": NSNull()]))
        XCTAssertNil(WebBridgeMessage.parse(["type": "setStatus", "value": "Hi", "bundleID": " "]))
    }
}
