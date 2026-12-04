import XCTest
@testable import HarborCore

final class ExtensionScriptOutputTests: XCTestCase {
    func testJSONFull() throws {
        let out = try ScriptOutputParser.parse("""
        {"title": "42", "subtitle": "stars", "value": 1200, "progress": 1.4, "symbol": "star.fill", "color": "#FFD60A",
         "badge": 3, "href": "https://example.com",
         "items": [{"title": "repo", "value": "12", "sfimage": "book", "progress": "40%"}, "plain"]}
        """)
        XCTAssertEqual(out.title, "42")
        XCTAssertEqual(out.subtitle, "stars")
        XCTAssertEqual(out.value, "1200")
        XCTAssertEqual(out.progress, 1)            // clamped
        XCTAssertEqual(out.symbol, "star.fill")
        XCTAssertEqual(out.color, RGBAColor(hex: "#FFD60A"))
        XCTAssertEqual(out.badge, "3")
        XCTAssertEqual(out.items.count, 2)
        XCTAssertEqual(out.items[0].symbol, "book")
        XCTAssertEqual(out.items[0].progress ?? -1, 0.4, accuracy: 0.0001)
        XCTAssertEqual(out.items[1].title, "plain")
    }

    func testJSONInvalid() {
        XCTAssertThrowsError(try ScriptOutputParser.parse("{not json")) { e in
            guard case ScriptOutputError.invalidJSON = e else { return XCTFail("\(e)") }
        }
    }

    func testEmpty() {
        XCTAssertThrowsError(try ScriptOutputParser.parse("  \n ")) { XCTAssertEqual($0 as? ScriptOutputError, .emptyOutput) }
    }

    func testSwiftBarText() throws {
        let out = try ScriptOutputParser.parse("""
        ☀️ 21° | sfimage=sun.max color=#FF9F0A progress=0.5 href="https://weather.example"
        Sunny in Lisbon
        ---
        Wind | value=12km/h sfimage=wind
        --Gusts | value="30 km/h"
        Humidity | value=40% color=blue
        """)
        XCTAssertEqual(out.title, "☀️ 21°")
        XCTAssertEqual(out.subtitle, "Sunny in Lisbon")
        XCTAssertEqual(out.symbol, "sun.max")
        XCTAssertEqual(out.color, RGBAColor(hex: "#FF9F0A"))
        XCTAssertEqual(out.progress, 0.5)
        XCTAssertEqual(out.href, "https://weather.example")
        XCTAssertEqual(out.items.map(\.title), ["Wind", "Gusts", "Humidity"])
        XCTAssertEqual(out.items[1].value, "30 km/h")
        XCTAssertNil(out.items[2].color) // "blue" is not hex
    }

    func testParamsQuotingAndCase() {
        let p = ScriptOutputParser.parseParams(#"Color=red bare href='a b' value="say \"hi\"""#)
        XCTAssertEqual(p["color"], "red")
        XCTAssertEqual(p["href"], "a b")
        XCTAssertEqual(p["value"], "say \"hi\"")
        XCTAssertNil(p["bare"])
    }

    func testPlainSingleLine() throws {
        let out = try ScriptOutputParser.parse(Data("up 3 days\n".utf8))
        XCTAssertEqual(out.title, "up 3 days")
        XCTAssertTrue(out.items.isEmpty)
        XCTAssertFalse(out.isEmpty)
    }
}
