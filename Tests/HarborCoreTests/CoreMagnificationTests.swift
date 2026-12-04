import XCTest
@testable import HarborCore

final class CoreMagnificationTests: XCTestCase {
    func testScaleFalloff() {
        let m = Magnification(baseSize: 60, amplitude: 0.72)
        XCTAssertEqual(m.scale(distance: 0), 1.72, accuracy: 1e-9)
        XCTAssertEqual(m.scale(distance: 1000), 1)
        XCTAssertEqual(m.scale(distance: 60 * 2.6), 1, accuracy: 1e-9)
        XCTAssertGreaterThan(m.scale(distance: 30), m.scale(distance: 60))
        XCTAssertEqual(m.scale(distance: -30), m.scale(distance: 30), accuracy: 1e-12)
    }

    func testOffLevelNeverScales() {
        let m = Magnification(baseSize: 60, level: .off)
        XCTAssertEqual(m.scales(centers: [0, 60, 120], pointer: 60), [1, 1, 1])
    }

    func testNoPointerAllOnes() {
        let m = Magnification(baseSize: 60, level: .large)
        XCTAssertEqual(m.scales(centers: [0, 100], pointer: nil), [1, 1])
    }

    func testLayoutWithoutPointerIsResting() {
        let m = Magnification(baseSize: 60, level: .large)
        let r = m.layout(widths: [60, 60, 60], magnifiable: [true, true, true], gap: 10, pointer: nil)
        XCTAssertEqual(r.offsets, [0, 70, 140])
        XCTAssertEqual(r.totalWidth, 200)
        XCTAssertEqual(r.scales, [1, 1, 1])
    }

    func testWidgetsAreNotMagnified() {
        let m = Magnification(baseSize: 60, level: .large)
        let r = m.layout(widths: [60, 150], magnifiable: [true, false], gap: 10, pointer: 100)
        XCTAssertEqual(r.scales[1], 1)
    }

    func testLayoutGrowsAndStaysOrdered() {
        let m = Magnification(baseSize: 60, level: .large)
        let widths = Array(repeating: 60.0, count: 7)
        let r = m.layout(widths: widths, magnifiable: Array(repeating: true, count: 7), gap: 10, pointer: 245)
        XCTAssertGreaterThan(r.totalWidth, 7 * 60 + 60)
        for i in 1..<r.offsets.count { XCTAssertGreaterThan(r.offsets[i], r.offsets[i - 1]) }
        // Hovered (index 3, centre 240) is the largest.
        XCTAssertEqual(r.scales.firstIndex(of: r.scales.max()!), 3)
    }

    func testCentrePointerGrowsSymmetrically() {
        let m = Magnification(baseSize: 60, level: .medium)
        let r = m.layout(widths: [60, 60, 60], magnifiable: [true, true, true], gap: 10, pointer: 100)
        let leftOverflow = -r.offsets[0]
        let rightOverflow = (r.offsets[2] + 60 * r.scales[2]) - 200
        XCTAssertEqual(leftOverflow, rightOverflow, accuracy: 1e-6)
    }

    func testLevelAmplitudesIncrease() {
        let levels = MagnificationLevel.allCases.map(\.amplitude)
        XCTAssertEqual(levels, levels.sorted())
        XCTAssertEqual(MagnificationLevel.off.amplitude, 0)
    }
}
