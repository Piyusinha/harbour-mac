import XCTest
@testable import HarborCore

final class DockAutoHideTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000)

    func testNeverModeStaysVisible() {
        var c = AutoHideController(mode: .never)
        XCTAssertTrue(c.update(AutoHideInput(isFullScreen: true), now: t0))
        XCTAssertEqual(c.state, .visible)
    }

    func testAlwaysModeHidesAfterDelayAndRevealsAtEdge() {
        var c = AutoHideController(mode: .always, revealDelay: 0.2, hideDelay: 0.5)
        XCTAssertTrue(c.update(AutoHideInput(), now: t0))           // pending hide
        XCTAssertEqual(c.nextDeadline, t0 + 0.5)
        XCTAssertTrue(c.tick(now: t0 + 0.3))
        XCTAssertFalse(c.tick(now: t0 + 0.5))
        XCTAssertEqual(c.state, .hidden)
        XCTAssertFalse(c.update(AutoHideInput(pointerAtEdge: true), now: t0 + 1))
        XCTAssertFalse(c.tick(now: t0 + 1.1))
        XCTAssertTrue(c.tick(now: t0 + 1.2))
        // Pointer over dock keeps it shown.
        XCTAssertTrue(c.update(AutoHideInput(pointerOverDock: true), now: t0 + 5))
        XCTAssertEqual(c.state, .visible)
    }

    func testRevealCancelledWhenPointerLeavesEdge() {
        var c = AutoHideController(mode: .always, revealDelay: 0.2, hideDelay: 0)
        c.update(AutoHideInput(), now: t0)
        XCTAssertEqual(c.state, .hidden)
        c.update(AutoHideInput(pointerAtEdge: true), now: t0 + 1)
        c.update(AutoHideInput(), now: t0 + 1.1)
        XCTAssertEqual(c.state, .hidden)
    }

    func testPinnedOpenWins() {
        var c = AutoHideController(mode: .always, hideDelay: 0)
        XCTAssertTrue(c.update(AutoHideInput(isPinnedOpen: true), now: t0))
    }

    func testFullScreenOnly() {
        var c = AutoHideController(mode: .fullScreenOnly, hideDelay: 0)
        XCTAssertTrue(c.update(AutoHideInput(), now: t0))
        XCTAssertFalse(c.update(AutoHideInput(isFullScreen: true), now: t0 + 1))
    }

    func testWhenOverlapped() {
        var c = AutoHideController(mode: .whenOverlapped, hideDelay: 0)
        XCTAssertTrue(c.update(AutoHideInput(), now: t0))
        XCTAssertFalse(c.update(AutoHideInput(isOverlapped: true), now: t0 + 1))
    }
}

final class DockBounceTests: XCTestCase {
    func testLaunchBounceIsPeriodicAndNonNegative() {
        let p = BounceAnimation.period
        XCTAssertEqual(BounceAnimation.offset(elapsed: 0, iconSize: 60, style: .launch), 0)
        XCTAssertEqual(BounceAnimation.offset(elapsed: p / 2, iconSize: 60, style: .launch), 60 * 0.42, accuracy: 0.001)
        XCTAssertEqual(BounceAnimation.offset(elapsed: p * 1.5, iconSize: 60, style: .launch), 60 * 0.42, accuracy: 0.001)
        for i in 0..<50 { XCTAssertGreaterThanOrEqual(BounceAnimation.offset(elapsed: Double(i) * 0.07, iconSize: 60, style: .launch), 0) }
    }

    func testAttentionDecaysAndStops() {
        let p = BounceAnimation.period
        let first = BounceAnimation.offset(elapsed: p / 2, iconSize: 60, style: .attention)
        let second = BounceAnimation.offset(elapsed: p * 1.5, iconSize: 60, style: .attention)
        XCTAssertGreaterThan(first, second)
        XCTAssertEqual(BounceAnimation.offset(elapsed: p * 3.5, iconSize: 60, style: .attention), 0)
        XCTAssertTrue(BounceAnimation.isFinished(elapsed: p * 3, style: .attention))
        XCTAssertFalse(BounceAnimation.isFinished(elapsed: 100, style: .launch))
    }

    func testLandingTimeRoundsUpToHop() {
        let p = BounceAnimation.period
        XCTAssertEqual(BounceAnimation.landingTime(stopRequestedAt: p * 1.2), p * 2, accuracy: 1e-9)
    }
}

final class DockGeometryTests: XCTestCase {
    let screen = Rect(x: 0, y: 0, width: 1440, height: 900)

    func testPanelFrames() {
        XCTAssertEqual(DockGeometry.panelFrame(screen: screen, position: .bottom, thickness: 300), Rect(x: 0, y: 0, width: 1440, height: 300))
        XCTAssertEqual(DockGeometry.panelFrame(screen: screen, position: .left, thickness: 300), Rect(x: 0, y: 0, width: 300, height: 900))
        XCTAssertEqual(DockGeometry.panelFrame(screen: screen, position: .right, thickness: 300), Rect(x: 1140, y: 0, width: 300, height: 900))
        // Clamped to screen size.
        XCTAssertEqual(DockGeometry.panelFrame(screen: screen, position: .bottom, thickness: 5000).height, 900)
    }

    func testSecondaryDisplayOffsets() {
        let s2 = Rect(x: 1440, y: -200, width: 1920, height: 1080)
        XCTAssertEqual(DockGeometry.panelFrame(screen: s2, position: .right, thickness: 100), Rect(x: 3260, y: -200, width: 100, height: 1080))
    }

    func testFittedIconSize() {
        XCTAssertEqual(DockGeometry.fittedIconSize(requested: 60, contentLength: 1000, available: 1400), 60)
        XCTAssertEqual(DockGeometry.fittedIconSize(requested: 60, contentLength: 2000, available: 1000), 30)
        XCTAssertEqual(DockGeometry.fittedIconSize(requested: 60, contentLength: 20000, available: 1000), 24)
    }

    func testMetricsMatchCanvas() {
        let m = DockGeometry.Metrics(iconSize: 60, rowMode: .two)
        XCTAssertEqual(m.widgetUnit, 72)
        XCTAssertEqual(m.itemGap, 10)
        XCTAssertEqual(m.padding, 10)
        XCTAssertEqual(m.cornerRadius, 28)
        let row: [DockItemContent] = [.app(KnownApp.finder), .divider, .trash]
        XCTAssertEqual(m.rowLength(row), 60 + (1 + 2 * m.dividerMargin) + 60 + 20)
        XCTAssertEqual(m.extent(of: BuiltinWidget.nowPlaying.makeItem(size: .large).content), 72 * 3 + 20)
    }

    func testDisplayPlacement() {
        let a = DisplayInfo(id: "A", name: "A", frame: Rect(x: 0, y: 0, width: 100, height: 100), visibleFrame: .zero, isMain: true)
        let b = DisplayInfo(id: "B", name: "B", frame: Rect(x: 100, y: 0, width: 100, height: 100), visibleFrame: .zero, isMain: false)
        XCTAssertEqual(DisplayPlacement.displays(for: .mainOnly, all: [b, a], pointer: nil).map(\.id), ["A"])
        XCTAssertEqual(DisplayPlacement.displays(for: .perDisplay, all: [a, b], pointer: nil).count, 2)
        XCTAssertEqual(DisplayPlacement.displays(for: .followPointer, all: [a, b], pointer: (150, 50)).map(\.id), ["B"])
        XCTAssertEqual(DisplayPlacement.displays(for: .followPointer, all: [a, b], pointer: (900, 50)).map(\.id), ["A"])
        XCTAssertTrue(DisplayPlacement.displays(for: .mirrored, all: [], pointer: nil).isEmpty)
    }
}
