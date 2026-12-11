import XCTest
@testable import HarborCore

final class WindowCaptureSettingTests: XCTestCase {
    func testOlderSettingsKeepCapturingOn() throws {
        let old = #"{"windowPreviewsOnHover": true}"#.data(using: .utf8)!
        let b = try JSONDecoder().decode(DockBehaviour.self, from: old)
        XCTAssertTrue(b.captureWindowImages)
    }

    func testCaptureSettingRoundTrips() throws {
        var b = DockBehaviour()
        b.captureWindowImages = false
        let back = try JSONDecoder().decode(DockBehaviour.self, from: JSONEncoder().encode(b))
        XCTAssertFalse(back.captureWindowImages)
    }

    func testNoThumbnailsWhileCaptureIsOff() async {
        let w = FakeWindowService(thumbnailData: Data([1, 2, 3]))
        let window = WindowInfo(windowID: 7, processID: 1, title: "Doc", frame: HarborRect(x: 0, y: 0, width: 100, height: 100))
        let on = await w.thumbnail(for: window, maxSize: .init(width: 10, height: 10))
        XCTAssertNotNil(on)
        w.capturesWindowImages = false
        let off = await w.thumbnail(for: window, maxSize: .init(width: 10, height: 10))
        XCTAssertNil(off)
    }
}
