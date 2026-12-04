import XCTest
@testable import HarborCore

final class WidgetDesignTests: XCTestCase {
    func testDesignScaleMapsRenderScaleToCanvasUnit() {
        // unit 80 → render scale 80/72 → design scale 1.
        XCTAssertEqual(WidgetDesign.designScale(renderScale: 80.0 / 72.0), 1, accuracy: 1e-9)
        XCTAssertEqual(WidgetDesign.designScale(renderScale: 1), 0.9, accuracy: 1e-9)
        XCTAssertEqual(WidgetDesign.designScale(renderScale: 0), 1)
        XCTAssertEqual(WidgetDesign.designScale(renderScale: .nan), 1)
    }

    func testTracking() {
        XCTAssertEqual(WidgetDesign.tracking(em: 0.06, fontSize: 10), 0.6, accuracy: 1e-9)
    }

    func testRingGeometryMatchesViewBox() {
        let big = WidgetDesign.Ring(box: 62, viewBoxStroke: 4)
        XCTAssertEqual(big.pathDiameter, 49.6, accuracy: 1e-9)
        XCTAssertEqual(big.lineWidth, 6.2, accuracy: 1e-9)
        let small = WidgetDesign.Ring(box: 42, viewBoxStroke: 4.5)
        XCTAssertEqual(small.pathDiameter, 33.6, accuracy: 1e-9)
        XCTAssertEqual(small.lineWidth, 4.725, accuracy: 1e-9)
        XCTAssertEqual(WidgetDesign.Ring(box: -5, viewBoxStroke: 4).pathDiameter, 0)
    }

    func testTemperatureRingFraction() {
        XCTAssertEqual(WidgetDesign.temperatureRingFraction(celsius: 47), 0.564, accuracy: 1e-9)
        XCTAssertEqual(WidgetDesign.temperatureRingFraction(celsius: 120), 1)
        XCTAssertEqual(WidgetDesign.temperatureRingFraction(celsius: -10), 0)
        XCTAssertEqual(WidgetDesign.temperatureRingFraction(celsius: nil), 0)
    }

    func testWeatherSky() {
        XCTAssertFalse(WidgetDesign.weatherUsesNightSky(tone: .light, isDaylight: true))
        XCTAssertTrue(WidgetDesign.weatherUsesNightSky(tone: .dark, isDaylight: true))
        XCTAssertTrue(WidgetDesign.weatherUsesNightSky(tone: .glass, isDaylight: false))
    }

    func testCompactHourLabel() {
        XCTAssertEqual(WidgetDesign.compactHourLabel("8 PM"), "8PM")
        XCTAssertEqual(WidgetDesign.compactHourLabel("10\u{202F}AM"), "10AM")
        XCTAssertEqual(WidgetDesign.compactHourLabel("20"), "20")
        XCTAssertEqual(WidgetDesign.compactHourLabel("20 Uhr"), "20 Uhr")
        XCTAssertEqual(WidgetDesign.compactHourLabel("Now"), "Now")
    }

    func testTrackLength() {
        XCTAssertEqual(WidgetDesign.trackLength(238), "3:58")
        XCTAssertEqual(WidgetDesign.trackLength(nil), "\u{2013}:\u{2013}\u{2013}")
        XCTAssertEqual(WidgetDesign.trackLength(0), "\u{2013}:\u{2013}\u{2013}")
    }

    func testWeatherLine() {
        XCTAssertEqual(WidgetDesign.weatherLine(condition: "Clear", high: 21, low: 12, compact: false), "Clear \u{00B7} H:21° L:12°")
        XCTAssertEqual(WidgetDesign.weatherLine(condition: "Clear", high: 21.4, low: 11.6, compact: true), "H:21° L:12°")
    }
}
