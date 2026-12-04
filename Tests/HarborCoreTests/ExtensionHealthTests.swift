import XCTest
@testable import HarborCore

/// Failure tracking, Safe Mode, the developer log buffer, reload toasts and
/// WidgetLoader's stale-while-revalidate state.
final class ExtensionHealthTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func manifest(_ id: String = "com.example.x") -> ExtensionManifest {
        ExtensionManifest(id: id, name: "X", version: SemanticVersion(1), runtime: .web, entry: "index.html",
                          permissions: [], widgets: [WidgetContribution(kind: "main", name: "X")])
    }

    // MARK: Failure policy

    func testThreeFailuresInsideTheWindowStopTheExtension() {
        let policy = ExtensionFailurePolicy.standard
        var state = ExtensionUserState()
        var outcome = policy.recording(failureAt: t0, in: state)
        XCTAssertFalse(outcome.didStop); XCTAssertEqual(outcome.count, 1)
        state = outcome.state
        outcome = policy.recording(failureAt: t0.addingTimeInterval(60), in: state)
        XCTAssertFalse(outcome.didStop); XCTAssertEqual(outcome.count, 2)
        state = outcome.state
        outcome = policy.recording(failureAt: t0.addingTimeInterval(120), in: state)
        XCTAssertTrue(outcome.didStop)
        XCTAssertFalse(outcome.state.isEnabled)
        XCTAssertTrue(outcome.state.stoppedResponding)
        XCTAssertEqual(outcome.state.recentFailures.count, 3)
    }

    func testFailuresOutsideTheWindowDoNotCount() {
        let policy = ExtensionFailurePolicy(limit: 3, window: 300)
        var state = policy.recording(failureAt: t0, in: ExtensionUserState()).state
        state = policy.recording(failureAt: t0.addingTimeInterval(100), in: state).state
        let outcome = policy.recording(failureAt: t0.addingTimeInterval(301), in: state)
        XCTAssertFalse(outcome.didStop)
        XCTAssertEqual(outcome.count, 2, "the first failure fell out of the 5-minute window")
        XCTAssertTrue(outcome.state.isEnabled)
    }

    func testAlreadyDisabledExtensionIsOnlyCounted() {
        let policy = ExtensionFailurePolicy.standard
        var state = ExtensionUserState(isEnabled: false)
        for i in 0..<4 { state = policy.recording(failureAt: t0.addingTimeInterval(Double(i)), in: state).state }
        XCTAssertFalse(state.stoppedResponding)
        XCTAssertEqual(state.recentFailures.count, 3, "kept at most `limit` timestamps")
    }

    func testFutureTimestampsAreIgnored() {
        let policy = ExtensionFailurePolicy.standard
        let state = ExtensionUserState(recentFailures: [t0.addingTimeInterval(3_600)])
        XCTAssertEqual(policy.recentFailures(in: state, now: t0), [])
    }

    func testReenableAndUserToggleClearTheStoppedFlag() {
        let stopped = ExtensionUserState(isEnabled: false, recentFailures: [t0, t0, t0], stoppedResponding: true)
        let re = ExtensionFailurePolicy.reenabled(stopped)
        XCTAssertTrue(re.isEnabled); XCTAssertFalse(re.stoppedResponding); XCTAssertEqual(re.recentFailures, [])
        let off = ExtensionFailurePolicy.userSetEnabled(false, stopped)
        XCTAssertFalse(off.isEnabled); XCTAssertFalse(off.stoppedResponding)
        XCTAssertEqual(off.recentFailures.count, 3)
    }

    func testStoppedStatusPillNoteAndAction() {
        let resolver = ExtensionStatusResolver(validator: ManifestValidator(hostVersion: SemanticVersion(1)))
        let stopped = ExtensionUserState(isEnabled: false, stoppedResponding: true)
        let status = resolver.status(for: manifest(), state: stopped, loadError: "boom")
        XCTAssertEqual(status, .error("Stopped responding 3×"))
        XCTAssertEqual(status.pillTitle, "Error")
        XCTAssertEqual(ExtensionRowNote.text(manifest: manifest(), status: status, isBuiltin: false, lastError: "boom"),
                       "Stopped responding 3 times, so Harbor turned it off")
        XCTAssertEqual(status.rowAction(isBuiltin: false, isEnabled: false, stoppedResponding: true), .reenable)
        XCTAssertEqual(ExtensionRowAction.reenable.title, "Re-enable")
        // An ordinary error keeps Retry.
        XCTAssertEqual(ExtensionStatus.error("boom").rowAction(isBuiltin: false, isEnabled: true, stoppedResponding: false), .retry)
        // A user-disabled extension is plain Disabled.
        XCTAssertEqual(resolver.status(for: manifest(), state: ExtensionUserState(isEnabled: false)), .disabled)
        XCTAssertNil(ExtensionStatus.disabled.rowAction(isBuiltin: false, isEnabled: true, stoppedResponding: false, pausedBySafeMode: true))
    }

    func testOnlyFolderExtensionsAreTracked() {
        XCTAssertTrue(ExtensionFailurePolicy.tracks(isBuiltin: false))
        XCTAssertFalse(ExtensionFailurePolicy.tracks(isBuiltin: true))
    }

    func testUserStateDecodesWithoutNewFieldsAndRoundTrips() throws {
        let old = try JSONDecoder().decode(ExtensionUserState.self, from: Data(#"{"isEnabled":false}"#.utf8))
        XCTAssertEqual(old.recentFailures, [])
        XCTAssertFalse(old.stoppedResponding)
        // A malformed failure list doesn't throw away the rest of the state.
        let bad = try JSONDecoder().decode(ExtensionUserState.self, from: Data(#"{"isEnabled":false,"recentFailures":"x","stoppedResponding":true}"#.utf8))
        XCTAssertFalse(bad.isEnabled); XCTAssertTrue(bad.stoppedResponding); XCTAssertEqual(bad.recentFailures, [])

        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let state = ExtensionUserState(isEnabled: false, recentFailures: [t0], stoppedResponding: true)
        XCTAssertEqual(try dec.decode(ExtensionUserState.self, from: enc.encode(state)), state)
    }

    // MARK: Safe Mode

    func testConsecutiveCrashCounting() {
        XCTAssertEqual(SafeModePolicy.consecutiveCrashes(previous: 0, previousSessionCrashed: true), 1)
        XCTAssertEqual(SafeModePolicy.consecutiveCrashes(previous: 1, previousSessionCrashed: true), 2)
        XCTAssertEqual(SafeModePolicy.consecutiveCrashes(previous: 5, previousSessionCrashed: false), 0)
        XCTAssertEqual(SafeModePolicy.parseCount("2\n"), 2)
        XCTAssertEqual(SafeModePolicy.parseCount("junk"), 0)
        XCTAssertEqual(SafeModePolicy.parseCount(nil), 0)
        XCTAssertEqual(SafeModePolicy.parseCount("-3"), 0)
    }

    func testSafeModeReason() {
        XCTAssertNil(SafeModePolicy.reason(shiftHeld: false, consecutiveCrashes: 1))
        XCTAssertEqual(SafeModePolicy.reason(shiftHeld: false, consecutiveCrashes: 2), .repeatedCrashes(2))
        XCTAssertEqual(SafeModePolicy.reason(shiftHeld: true, consecutiveCrashes: 3), .shiftKey)
        XCTAssertTrue(SafeModePolicy.pauses(isBuiltin: false))
        XCTAssertFalse(SafeModePolicy.pauses(isBuiltin: true))
        XCTAssertEqual(SafeModePolicy.bannerTitle, "Safe Mode — extensions paused")
        XCTAssertTrue(SafeModePolicy.message(for: .repeatedCrashes(2)).contains("2 times in a row"))
        XCTAssertTrue(SafeModePolicy.message(for: .shiftKey).contains("Shift"))
    }

    // MARK: Log buffer

    func testLogBufferIsARingBuffer() {
        var buffer = ExtensionLogBuffer(capacity: 3)
        for i in 0..<5 { buffer.append(ExtensionLogEntry(date: t0, level: .info, source: .logger, message: "m\(i)")) }
        XCTAssertEqual(buffer.entries.map(\.message), ["m2", "m3", "m4"])
        XCTAssertEqual(buffer.droppedCount, 2)
        buffer.append(ExtensionLogEntry(date: t0, level: .info, source: .logger, message: "m5"))
        XCTAssertEqual(buffer.entries.map(\.message), ["m3", "m4", "m5"])
        buffer.clear()
        XCTAssertTrue(buffer.isEmpty); XCTAssertEqual(buffer.droppedCount, 0)
    }

    func testLogBufferSplitsStderrAndTruncates() {
        var buffer = ExtensionLogBuffer()
        buffer.appendLines("first\n\n  second  \r\nthird", date: t0, level: .warning, source: .stderr)
        XCTAssertEqual(buffer.entries.map(\.message), ["first", "second", "third"])
        buffer.append(ExtensionLogEntry(date: t0, level: .info, source: .console, message: String(repeating: "x", count: 5_000)))
        XCTAssertEqual(buffer.entries.last?.message.count, ExtensionLogBuffer.maxMessageLength + 1)
    }

    func testLogFormatting() {
        var buffer = ExtensionLogBuffer(capacity: 1)
        let utc = TimeZone(identifier: "UTC")!
        let date = Date(timeIntervalSince1970: 3_723.045)   // 01:02:03.045 UTC
        buffer.append(ExtensionLogEntry(date: date, level: .info, source: .logger, message: "a"))
        buffer.append(ExtensionLogEntry(date: date, level: .warning, source: .stderr, message: "b"))
        XCTAssertEqual(buffer.formatted(timeZone: utc), "(1 older lines dropped)\n01:02:03.045 [stderr] warning: b")
        XCTAssertEqual(ExtensionLogBuffer.level(forConsoleMethod: "warn"), .warning)
        XCTAssertEqual(ExtensionLogBuffer.level(forConsoleMethod: "error"), .error)
        XCTAssertEqual(ExtensionLogBuffer.level(forConsoleMethod: "log"), .info)
    }

    func testWebBridgeConsoleMessages() {
        XCTAssertEqual(WebBridgeMessage.parse(["type": "console", "level": "error", "message": "boom"]), .console(level: .error, message: "boom"))
        XCTAssertEqual(WebBridgeMessage.parse(["type": "console"]), .console(level: .info, message: ""))
    }

    // MARK: Toast

    func testToastCopy() {
        let ok = ExtensionToast(extensionID: "a", extensionName: "World Clock", outcome: .reloaded(duration: 0.94))
        XCTAssertEqual(ok.title, "Reloaded World Clock in 0.9 s")
        XCTAssertNil(ok.detail); XCTAssertFalse(ok.isError)
        let bad = ExtensionToast(extensionID: "a", extensionName: "World Clock", outcome: .failed("  manifest.json: bad  "))
        XCTAssertEqual(bad.title, "Couldn't reload World Clock")
        XCTAssertEqual(bad.detail, "manifest.json: bad")
        XCTAssertGreaterThan(bad.displayDuration, ok.displayDuration)
        XCTAssertEqual(ExtensionToast.formatDuration(0.04), "40 ms")
        XCTAssertEqual(ExtensionToast.formatDuration(12.4), "12 s")
        XCTAssertEqual(ExtensionToast.formatDuration(1), "1.0 s")
    }

    func testToastPlacement() {
        let screen = HarborRect(x: 0, y: 0, width: 1000, height: 800)
        let bottom = ExtensionToast.frame(screen: screen, position: .bottom, dockDepth: 80, edgeOffset: 8, size: (200, 40))
        XCTAssertEqual(bottom, HarborRect(x: 400, y: 100, width: 200, height: 40))
        let left = ExtensionToast.frame(screen: screen, position: .left, dockDepth: 80, edgeOffset: 0, size: (200, 40))
        XCTAssertEqual(left, HarborRect(x: 92, y: 380, width: 200, height: 40))
        let right = ExtensionToast.frame(screen: screen, position: .right, dockDepth: 80, edgeOffset: 0, size: (200, 40))
        XCTAssertEqual(right, HarborRect(x: 708, y: 380, width: 200, height: 40))
        // Never off screen.
        let huge = ExtensionToast.frame(screen: screen, position: .bottom, dockDepth: 5_000, edgeOffset: 0, size: (200, 40))
        XCTAssertEqual(huge.maxY, 800)
    }

    // MARK: WidgetLoader state (stale-while-revalidate)

    func testFirstLoadShowsLoadingThenReady() {
        var s = WidgetLoadState<Int>()
        XCTAssertEqual(s.phase, .placeholder)
        s.begin()
        XCTAssertEqual(s.phase, .loading); XCTAssertFalse(s.isRevalidating)
        s.succeed(1)
        XCTAssertEqual(s.phase, .ready); XCTAssertEqual(s.displayedValue, 1)
    }

    func testReloadKeepsTheLastValueVisible() {
        var s = WidgetLoadState<Int>()
        s.begin(); s.succeed(1)
        s.begin()
        XCTAssertEqual(s.phase, .ready, "no spinner while revalidating")
        XCTAssertTrue(s.isRevalidating)
        XCTAssertEqual(s.displayedValue, 1)
        s.succeed(2)
        XCTAssertEqual(s.displayedValue, 2); XCTAssertFalse(s.isRevalidating)
    }

    func testFailedRevalidationReportsErrorButKeepsValue() {
        var s = WidgetLoadState<Int>()
        s.begin(); s.succeed(1)
        s.begin(); s.fail("offline")
        XCTAssertEqual(s.phase, .error("offline"))
        XCTAssertEqual(s.value, 1)
        // Retrying after an error shows the spinner (the error tile was on screen).
        s.begin()
        XCTAssertEqual(s.phase, .loading)
        s.cancel()
        XCTAssertEqual(s.phase, .error("offline"))
        s.begin(); s.succeed(3)
        XCTAssertEqual(s.displayedValue, 3)
    }

    func testEmptyResultClearsTheValue() {
        var s = WidgetLoadState<Int>()
        s.begin(); s.succeed(1)
        s.begin(); s.succeedEmpty("Nothing")
        XCTAssertEqual(s.phase, .empty("Nothing"))
        XCTAssertNil(s.value)
        s.begin()
        XCTAssertEqual(s.phase, .loading)
    }

    func testCancelledRevalidationKeepsReady() {
        var s = WidgetLoadState<Int>()
        s.begin(); s.succeed(1)
        s.begin(); s.cancel()
        XCTAssertEqual(s.phase, .ready); XCTAssertFalse(s.isRevalidating)
    }
}
