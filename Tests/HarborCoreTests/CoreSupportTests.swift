import XCTest
@testable import HarborCore

final class CoreSupportTests: XCTestCase {
    func testHexParsing() {
        let c = RGBAColor(hex: "#0A84FF")
        XCTAssertEqual(c?.hexString, "#0A84FF")
        XCTAssertEqual(RGBAColor(hex: "fff")?.hexString, "#FFFFFF")
        XCTAssertEqual(RGBAColor(hex: "#11223380")?.hexString, "#11223380")
        XCTAssertNil(RGBAColor(hex: "#12345"))
        XCTAssertNil(RGBAColor(hex: "zzzzzz"))
    }

    func testColorClampingAndMix() {
        let c = RGBAColor(red: 2, green: -1, blue: 0.5, alpha: 9)
        XCTAssertEqual(c.red, 1); XCTAssertEqual(c.green, 0); XCTAssertEqual(c.alpha, 1)
        let mid = RGBAColor.black.mixed(with: .white, amount: 0.5)
        XCTAssertEqual(mid.red, 0.5, accuracy: 1e-9)
        XCTAssertEqual(RGBAColor.white.withAlpha(0.3).alpha, 0.3, accuracy: 1e-9)
    }

    func testLuminanceForeground() {
        XCTAssertTrue(RGBAColor.white.prefersDarkForeground)
        XCTAssertFalse(RGBAColor.black.prefersDarkForeground)
        XCTAssertFalse(RGBAColor.systemBlue.prefersDarkForeground)
        XCTAssertTrue(RGBAColor.systemYellow.prefersDarkForeground)
        XCTAssertEqual(RGBAColor.tintSwatches.count, 8)
    }

    func testJSONValueRoundTripAndAccessors() throws {
        let v: JSONValue = .object(["a": 1, "b": "x", "c": true, "d": nil, "e": .array([1.5])])
        let back = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(v))
        XCTAssertEqual(back, v)
        XCTAssertEqual(v["a"]?.intValue, 1)
        XCTAssertEqual(v["b"]?.stringValue, "x")
        XCTAssertEqual(v["c"]?.boolValue, true)
        XCTAssertTrue(v["d"]?.isNull ?? false)
        XCTAssertEqual(v["e"]?.arrayValue?.first?.doubleValue, 1.5)
        XCTAssertNil(v["zzz"])
    }

    func testJSONValueFromSerialization() throws {
        let obj = try JSONSerialization.jsonObject(with: Data(#"{"n": 2, "s": "t", "arr": [1, "x"], "nul": null}"#.utf8))
        let v = JSONValue(any: obj)
        XCTAssertEqual(v["n"]?.doubleValue, 2)
        XCTAssertEqual(v["s"], "t")
        XCTAssertEqual(v["arr"]?.arrayValue?.count, 2)
        XCTAssertEqual(v["nul"], .null)
    }

    func testBroadcasterReplayAndCancel() {
        let b = Broadcaster<Int>(initial: 1)
        var got: [Int] = []
        let sub = b.subscribe { got.append($0) }
        b.publish(2)
        XCTAssertEqual(got, [1, 2])
        XCTAssertEqual(b.subscriberCount, 1)
        sub.cancel()
        b.publish(3)
        XCTAssertEqual(got, [1, 2])
        XCTAssertEqual(b.subscriberCount, 0)
        var noReplay: [Int] = []
        let s2 = b.subscribe(replay: false) { noReplay.append($0) }
        XCTAssertEqual(noReplay, [])
        _ = s2
    }

    func testSubscriptionCancelsOnDeinit() {
        let b = Broadcaster<Int>()
        var count = 0
        // Discarding the handle immediately cancels delivery: callers must store it.
        _ = b.subscribe { _ in count += 1 }
        b.publish(1)
        XCTAssertEqual(count, 0)
        var set = Set<HarborSubscription>()
        b.subscribe { _ in count += 1 }.store(in: &set)
        XCTAssertEqual(count, 1, "replays the latest value")
        b.publish(2)
        XCTAssertEqual(count, 2)
    }

    func testManualClock() {
        let c = ManualClock(Date(timeIntervalSince1970: 0))
        c.advance(by: 5)
        XCTAssertEqual(c.now.timeIntervalSince1970, 5)
        c.set(Date(timeIntervalSince1970: 100))
        XCTAssertEqual(c.now.timeIntervalSince1970, 100)
    }

    func testRect() {
        let r = HarborRect(x: 10, y: 20, width: 100, height: 50)
        XCTAssertEqual(r.maxX, 110); XCTAssertEqual(r.midY, 45)
        XCTAssertTrue(r.contains(x: 50, y: 30))
        XCTAssertFalse(r.contains(x: 5, y: 30))
        XCTAssertEqual(HarborRect(r.cgRect), r)
    }

    func testNowPlayingExtrapolation() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var info = NowPlayingInfo(title: "T", duration: 100, elapsed: 10, elapsedTimestamp: t0, isPlaying: true)
        XCTAssertEqual(info.elapsed(at: t0.addingTimeInterval(5)), 15)
        XCTAssertEqual(info.elapsed(at: t0.addingTimeInterval(500)), 100)
        XCTAssertEqual(info.progress(at: t0.addingTimeInterval(40)) ?? 0, 0.5, accuracy: 1e-9)
        info.isPlaying = false
        XCTAssertEqual(info.elapsed(at: t0.addingTimeInterval(5)), 10)
        info.duration = nil
        XCTAssertNil(info.progress(at: t0))
    }

    func testSnapshotRatios() {
        let s = SystemSnapshot(memoryUsed: 4, memoryTotal: 8, diskUsed: 1, diskTotal: 4)
        XCTAssertEqual(s.memoryUsage, 0.5); XCTAssertEqual(s.diskUsage, 0.25)
        XCTAssertEqual(SystemSnapshot().memoryUsage, 0)
    }
}
