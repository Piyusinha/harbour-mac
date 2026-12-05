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
    func testLaunchBounceFollowsCanvasHops() {
        let p = BounceAnimation.period
        XCTAssertEqual(p, 0.34, accuracy: 1e-9)
        XCTAssertEqual(BounceAnimation.offset(elapsed: 0, iconSize: 60, style: .launch), 0)
        // Three decaying hops of 22, 13 and 6 pt for a 60 pt icon …
        XCTAssertEqual(BounceAnimation.offset(elapsed: p / 2, iconSize: 60, style: .launch), 22, accuracy: 0.001)
        XCTAssertEqual(BounceAnimation.offset(elapsed: p * 1.5, iconSize: 60, style: .launch), 13, accuracy: 0.001)
        XCTAssertEqual(BounceAnimation.offset(elapsed: p * 2.5, iconSize: 60, style: .launch), 6, accuracy: 0.001)
        // … repeated while the app is still launching.
        XCTAssertEqual(BounceAnimation.offset(elapsed: p * 3.5, iconSize: 60, style: .launch), 22, accuracy: 0.001)
        // Lands between hops.
        XCTAssertEqual(BounceAnimation.offset(elapsed: p, iconSize: 60, style: .launch), 0, accuracy: 0.001)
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
    let screen = HarborRect(x: 0, y: 0, width: 1440, height: 900)

    func testPanelFrames() {
        XCTAssertEqual(DockGeometry.panelFrame(screen: screen, position: .bottom, thickness: 300), HarborRect(x: 0, y: 0, width: 1440, height: 300))
        XCTAssertEqual(DockGeometry.panelFrame(screen: screen, position: .left, thickness: 300), HarborRect(x: 0, y: 0, width: 300, height: 900))
        XCTAssertEqual(DockGeometry.panelFrame(screen: screen, position: .right, thickness: 300), HarborRect(x: 1140, y: 0, width: 300, height: 900))
        // Clamped to screen size.
        XCTAssertEqual(DockGeometry.panelFrame(screen: screen, position: .bottom, thickness: 5000).height, 900)
    }

    func testSecondaryDisplayOffsets() {
        let s2 = HarborRect(x: 1440, y: -200, width: 1920, height: 1080)
        XCTAssertEqual(DockGeometry.panelFrame(screen: s2, position: .right, thickness: 100), HarborRect(x: 3260, y: -200, width: 100, height: 1080))
    }

    func testWidgetRowHeightAndCornerStyle() {
        let base = DockGeometry.Metrics(iconSize: 60, rowMode: .two)
        XCTAssertEqual(base, DockGeometry.Metrics(appearance: DockAppearance(iconSize: 60), rowMode: .two))
        let tall = DockGeometry.Metrics(appearance: DockAppearance(iconSize: 60, widgetRowHeight: 1.5), rowMode: .two)
        XCTAssertEqual(tall.widgetUnit, 90)
        XCTAssertEqual(DockGeometry.Metrics(iconSize: 60, rowMode: .one, widgetRowScale: 1.5).widgetUnit, 60)
        XCTAssertEqual(DockGeometry.Metrics(iconSize: 60, rowMode: .two, widgetRowScale: 9).widgetUnit, 96)
        XCTAssertEqual(tall.withIconSize(40).widgetUnit, 60)
        XCTAssertEqual(DockGeometry.Metrics(iconSize: 60, rowMode: .two, cornerStyle: .uniform).cornerRadius, 18)
        XCTAssertEqual(DockGeometry.Metrics(iconSize: 60, rowMode: .two, cornerStyle: .compact).cornerRadius, 10)
    }

    func testMinimizeIntoIconRestoresOnlyWhenAllMinimized() {
        let r = HarborRect(x: 0, y: 0, width: 10, height: 10)
        let a = WindowInfo(windowID: 1, processID: 9, title: "A", frame: r, isMinimized: true)
        let b = WindowInfo(windowID: 2, processID: 9, title: "B", frame: r, isMinimized: false)
        XCTAssertEqual(MinimizeIntoIcon.windowToRestore([a], enabled: true), a)
        XCTAssertNil(MinimizeIntoIcon.windowToRestore([a], enabled: false))
        XCTAssertNil(MinimizeIntoIcon.windowToRestore([a, b], enabled: true))
        XCTAssertNil(MinimizeIntoIcon.windowToRestore([], enabled: true))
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
        XCTAssertEqual(m.rowGap, 13)
        XCTAssertEqual(m.dividerLength, 42)
        XCTAssertEqual(m.indicatorOffset, 7)
        XCTAssertEqual(m.edgePadding, 12)
    }

    func testBodyIncludesRimAndEdgePadding() {
        let m = DockGeometry.Metrics(iconSize: 60, rowMode: .one)
        let row: [DockItemContent] = [.app(KnownApp.finder), .trash]
        // Canvas: padding pad / pad / pad+2 plus a 1 pt rim on every side.
        XCTAssertEqual(m.bodyDepth([row]), 60 + 10 + 12 + 2)
        XCTAssertEqual(m.bodyLength([row]), 130 + 20 + 2)
    }

    func testPopupHeadroomFitsTallestPopups() {
        // Bottom: a 10-file fan (10 × 36 + button + padding) plus the 22 pt gap.
        XCTAssertGreaterThanOrEqual(DockGeometry.popupHeadroom(for: .bottom), 10 * StackFanGeometry.rowPitch + 44 + DockIconDecorationMetrics.popupGap)
        // Sides: three window preview cards (3 × 214 + 20, 14 pt padding each side) open sideways.
        for side in [DockPosition.left, .right] {
            XCTAssertGreaterThanOrEqual(DockGeometry.popupHeadroom(for: side), 3 * 214 + 20 + 28 + DockIconDecorationMetrics.popupGap)
        }
    }

    func testClampedPopupCenter() {
        // Room to spare: unchanged.
        XCTAssertEqual(DockGeometry.clampedPopupCenter(700, extent: 300, panelLength: 1440), 700)
        // Near either end: pulled in so the whole pop-up (plus margin) fits.
        XCTAssertEqual(DockGeometry.clampedPopupCenter(20, extent: 300, panelLength: 1440), 160)
        XCTAssertEqual(DockGeometry.clampedPopupCenter(1430, extent: 300, panelLength: 1440), 1280)
        // Taller than the panel: pinned to the start rather than flipping past it.
        XCTAssertEqual(DockGeometry.clampedPopupCenter(50, extent: 2000, panelLength: 900), 460)
    }

    func testDisplayPlacement() {
        let a = DisplayInfo(id: "A", name: "A", frame: HarborRect(x: 0, y: 0, width: 100, height: 100), visibleFrame: .zero, isMain: true)
        let b = DisplayInfo(id: "B", name: "B", frame: HarborRect(x: 100, y: 0, width: 100, height: 100), visibleFrame: .zero, isMain: false)
        XCTAssertEqual(DisplayPlacement.displays(for: .mainOnly, all: [b, a], pointer: nil).map(\.id), ["A"])
        XCTAssertEqual(DisplayPlacement.displays(for: .perDisplay, all: [a, b], pointer: nil).count, 2)
        XCTAssertEqual(DisplayPlacement.displays(for: .followPointer, all: [a, b], pointer: (150, 50)).map(\.id), ["B"])
        XCTAssertEqual(DisplayPlacement.displays(for: .followPointer, all: [a, b], pointer: (900, 50)).map(\.id), ["A"])
        XCTAssertTrue(DisplayPlacement.displays(for: .mirrored, all: [], pointer: nil).isEmpty)
    }
}

final class DockSceneLayoutTests: XCTestCase {
    func makeInput(position: DockPosition = .bottom, pointer: (x: Double, y: Double)? = nil, hidden: Double = 0) -> DockSceneLayout.Input {
        let app = DockSceneLayout.Item(mainExtent: 60, crossExtent: 60, magnifiable: true)
        let widget = DockSceneLayout.Item(mainExtent: 154, crossExtent: 72, magnifiable: false)
        return .init(rows: [[app, app, app], [widget]], position: position, panelWidth: 1000, panelHeight: 400, iconSize: 60,
                     amplitude: 0.72, gap: 10, padding: 10, rowGap: 13, edgeOffset: 8, pointer: pointer, hiddenOffset: hidden)
    }

    func testRestingBottomLayoutIsCentredOnEdge() {
        let l = DockSceneLayout(makeInput())
        // Rest length = 3*60 + 2*10 = 200; body = 200 + 2*pad + 2*rim = 222 wide, centred.
        XCTAssertEqual(l.body.width, 222, accuracy: 0.001)
        // Depth: rows 72 + 60, row gap 13, padding 10 + 12, rim 2.
        XCTAssertEqual(l.body.height, 72 + 60 + 13 + 22 + 2, accuracy: 0.001)
        // Nearest row starts rim + pad + 2 above the body's edge side.
        XCTAssertEqual(l.body.maxY - l.items[1][0].maxY, 13, accuracy: 0.001)
        // Far row ends rim + pad below the body's far side.
        XCTAssertEqual(l.items[0][0].minY - l.body.minY, 11, accuracy: 0.001)
        // Items start rim + pad inside the body.
        XCTAssertEqual(l.items[0][0].minX - l.body.minX, 11, accuracy: 0.001)
        XCTAssertEqual(l.body.midX, 500, accuracy: 0.001)
        // Body sits edgeOffset above the bottom.
        XCTAssertEqual(l.body.maxY, 400 - 8, accuracy: 0.001)
        // Widget row (last) is nearest the edge; app row above it.
        XCTAssertLessThan(l.items[0][0].maxY, l.items[1][0].minY)
        XCTAssertNil(l.hoveredRow)
        XCTAssertEqual(l.scales[0], [1, 1, 1])
    }

    func testHoverMagnifiesOnlyTheHoveredRow() {
        let rest = DockSceneLayout(makeInput())
        let target = rest.items[0][1]
        let l = DockSceneLayout(makeInput(pointer: (target.midX, target.midY)))
        XCTAssertEqual(l.hoveredRow, 0)
        XCTAssertEqual(l.hoveredItem?.index, 1)
        XCTAssertEqual(l.scales[0][1], 1.72, accuracy: 0.001)
        XCTAssertEqual(l.scales[1], [1])
        XCTAssertGreaterThan(l.body.width, rest.body.width)
        // Magnified icons grow away from the edge, bottoms stay aligned.
        XCTAssertEqual(l.items[0][1].maxY, rest.items[0][1].maxY, accuracy: 0.001)
        XCTAssertGreaterThan(l.interactiveRect.height, l.body.height)
    }

    func testHoverRegionsCoverTilesButNotEmptySpaceAboveTheDock() {
        let rest = DockSceneLayout(makeInput())
        let target = rest.items[0][1]
        let l = DockSceneLayout(makeInput(pointer: (target.midX, target.midY)))
        func inside(_ x: Double, _ y: Double) -> Bool { l.hoverRegions.contains { $0.contains(x: x, y: y) } }
        let grown = l.items[0][1]
        // The magnified icon (above the body) stays interactive, so magnification holds.
        XCTAssertLessThan(grown.minY, l.body.minY)
        XCTAssertTrue(inside(grown.midX, grown.minY + 2))
        // Between two magnified icons: still inside (half a gap each side).
        XCTAssertTrue(inside(grown.maxX + 4, (l.items[0][2].minY + grown.minY) / 2 + 10))
        // Empty space above the dock's end (over its padding, no tile there): passes
        // through to the app underneath.
        let x = l.body.minX + 2, y = grown.minY + 2
        XCTAssertFalse(inside(x, y))
        XCTAssertTrue(l.interactiveRect.contains(x: x, y: y), "the old band would have swallowed it")
        // The body itself is always interactive.
        XCTAssertTrue(inside(l.body.midX, l.body.midY))
    }

    func testVerticalLeftAndRight() {
        let left = DockSceneLayout(makeInput(position: .left))
        XCTAssertEqual(left.body.minX, 8, accuracy: 0.001)
        XCTAssertEqual(left.body.midY, 200, accuracy: 0.001)
        let right = DockSceneLayout(makeInput(position: .right))
        XCTAssertEqual(right.body.maxX, 1000 - 8, accuracy: 0.001)
    }

    func testHiddenSlidesOffEdge() {
        let l = DockSceneLayout(makeInput(hidden: 200))
        XCTAssertGreaterThan(l.body.minY, 400)
    }

    func testInsertionIndex() {
        let l = DockSceneLayout(makeInput())
        let frames = l.items[0]
        XCTAssertEqual(l.insertionIndex(row: 0, excluding: 0, pointer: (frames[2].maxX + 5, 0), position: .bottom), 2)
        XCTAssertEqual(l.insertionIndex(row: 0, excluding: 2, pointer: (frames[0].minX + 1, 0), position: .bottom), 0)
    }
}

final class DockItemContentPresentationTests: XCTestCase {
    func testMagnifiableContent() {
        let app = AppReference(bundleIdentifier: "com.apple.Safari", displayName: "Safari")
        XCTAssertTrue(DockItemContent.app(app).isMagnifiable)
        XCTAssertTrue(DockItemContent.trash.isMagnifiable)
        XCTAssertTrue(DockItemContent.stack(FileStack(name: "Downloads", path: "/tmp")).isMagnifiable)
        XCTAssertFalse(DockItemContent.divider.isMagnifiable)
        XCTAssertFalse(DockItemContent.spacer.isMagnifiable)
    }

    func testStackSortTitlesAreDistinctAndNonEmpty() {
        let titles = StackSort.allCases.map(\.title)
        XCTAssertEqual(Set(titles).count, StackSort.allCases.count)
        XCTAssertFalse(titles.contains(where: \.isEmpty))
        XCTAssertEqual(StackSort.dateAdded.title, "Date Added")
    }
}
