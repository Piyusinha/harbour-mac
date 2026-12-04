import XCTest
@testable import HarborCore
final class SmokeTests: XCTestCase { func testDefault() { XCTAssertFalse(HarborSettings.makeDefault().spaces.isEmpty) } }
