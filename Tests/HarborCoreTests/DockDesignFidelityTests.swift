import XCTest
@testable import HarborCore

final class DockDesignFidelityTests: XCTestCase {
    func testIconDecorationsAt60() {
        let m = DockIconDecorationMetrics(iconSize: 60)
        XCTAssertEqual(m.cornerRadius, 13.4, accuracy: 0.001)
        XCTAssertEqual(m.badgeDiameter, 19)
        XCTAssertEqual(m.badgeFontSize, 11)
        XCTAssertEqual(m.badgeHorizontalPadding, 4)
        XCTAssertEqual(m.badgeOutset, 4)
        XCTAssertEqual(m.shadowY, 2.4, accuracy: 0.001)
    }

    func testLiveProgressAt56() {
        let m = DockIconDecorationMetrics(iconSize: 56)
        XCTAssertEqual(m.progressRingDiameter, 22.5, accuracy: 0.001)
        XCTAssertEqual(m.progressRingLineWidth, 3, accuracy: 0.001)
        XCTAssertEqual(m.progressBarSideInset, 7, accuracy: 0.001)
        XCTAssertEqual(m.progressBarBottomInset, 5, accuracy: 0.001)
        XCTAssertEqual(m.progressBarWidth, 42, accuracy: 0.001)
    }

    func testFolderGridFitsTile() {
        for size in [24.0, 46, 60, 80, 128] {
            let m = DockIconDecorationMetrics(iconSize: size)
            XCTAssertEqual(3 * m.folderCell + 2 * m.folderGap + 2 * m.folderPadding, size, accuracy: 0.001)
            XCTAssertGreaterThan(m.folderCell, 0)
        }
        let m = DockIconDecorationMetrics(iconSize: 60)
        XCTAssertEqual(m.folderPadding, 8)
        XCTAssertEqual(m.folderGap, 3)
        XCTAssertEqual(m.folderMiniRadius, 3)
    }

    func testBadgeText() {
        XCTAssertNil(DockBadgeText.display(nil))
        XCTAssertNil(DockBadgeText.display("  "))
        XCTAssertEqual(DockBadgeText.display("3"), "3")
        XCTAssertEqual(DockBadgeText.display("99"), "99")
        XCTAssertEqual(DockBadgeText.display("100"), "99+")
        XCTAssertEqual(DockBadgeText.display("1204"), "99+")
        XCTAssertEqual(DockBadgeText.display("New"), "New")
    }

    func testStackFanMatchesCanvas() {
        // Canvas offsets from the right: 147, 151, 157, 165; tilt 3–12°; 36 pt apart.
        let shifts = (0..<4).map { StackFanGeometry.item($0).shift }
        XCTAssertEqual(shifts, [0, 4, 10, 18])
        XCTAssertEqual((0..<4).map { StackFanGeometry.item($0).rotationDegrees }, [3, 6, 9, 12])
        XCTAssertEqual(StackFanGeometry.item(3).rise, 108)
        XCTAssertEqual(StackFanGeometry.item(-1), StackFanGeometry.item(0))
    }

    func testWiggleIsFixedCanvasTiltWithOptionalBreath() {
        XCTAssertEqual(DockIconDecorationMetrics.wiggleTilt(index: 0), -1.3)
        XCTAssertEqual(DockIconDecorationMetrics.wiggleTilt(index: 3), 1.3)
        for t in stride(from: 0.0, through: 3.2, by: 0.1) {
            XCTAssertEqual(DockIconDecorationMetrics.wiggleAngle(index: 2, time: t, animated: false), -1.3)
            let animated = DockIconDecorationMetrics.wiggleAngle(index: 1, time: t, animated: true)
            XCTAssertGreaterThan(animated, 0, "breathing never flips the tilt")
            XCTAssertLessThanOrEqual(abs(animated - 1.3), DockIconDecorationMetrics.wiggleBreathDegrees + 1e-9)
        }
    }

    func testWiggleAlternates() {
        XCTAssertEqual(DockIconDecorationMetrics.wiggleSign(index: 0), -1)
        XCTAssertEqual(DockIconDecorationMetrics.wiggleSign(index: 1), 1)
    }
}
