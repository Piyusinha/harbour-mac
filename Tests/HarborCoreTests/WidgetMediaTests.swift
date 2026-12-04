import XCTest
@testable import HarborCore

final class WidgetMediaTests: XCTestCase {
    func testParsesFullStreamLine() throws {
        let line = #"{"type":"data","diff":false,"payload":{"title":"Low Tide","artist":"Marina Vale","album":"Shore","playing":true,"duration":238,"elapsedTime":62,"bundleIdentifier":"com.apple.Music","timestamp":"2026-12-04T19:00:00Z"}}"#
        let parsed = try XCTUnwrap(MediaControlParser.parseStreamLine(line))
        XCTAssertFalse(parsed.isDiff)
        var merger = MediaControlStateMerger()
        let state = merger.apply(parsed)
        let info = try XCTUnwrap(NowPlayingInfo.from(mediaControlPayload: state))
        XCTAssertEqual(info.title, "Low Tide")
        XCTAssertEqual(info.artist, "Marina Vale")
        XCTAssertEqual(info.source, .appleMusic)
        XCTAssertTrue(info.isPlaying)
        XCTAssertEqual(info.duration, 238)
        XCTAssertEqual(info.elapsedTimestamp, ISO8601DateFormatter().date(from: "2026-12-04T19:00:00Z"))
        // Extrapolation: 10 s later while playing.
        XCTAssertEqual(info.elapsed(at: info.elapsedTimestamp.addingTimeInterval(10)) ?? 0, 72, accuracy: 0.001)
    }

    func testDiffMergesAndRemovesNullKeys() throws {
        var merger = MediaControlStateMerger()
        merger.apply(try XCTUnwrap(MediaControlParser.parseStreamLine(#"{"type":"data","diff":false,"payload":{"title":"A","artist":"X","playing":true,"bundleIdentifier":"com.spotify.client"}}"#)))
        let state = merger.apply(try XCTUnwrap(MediaControlParser.parseStreamLine(#"{"type":"data","diff":true,"payload":{"playing":false,"artist":null}}"#)))
        XCTAssertEqual(state["playing"], .bool(false))
        XCTAssertNil(state["artist"])
        XCTAssertEqual(state["title"], "A")
        let info = try XCTUnwrap(NowPlayingInfo.from(mediaControlPayload: state))
        XCTAssertEqual(info.source, .spotify)
        XCTAssertFalse(info.isPlaying)
        XCTAssertEqual(info.playbackRate, 1)
    }

    func testEmptyPayloadMeansNothingPlaying() throws {
        var merger = MediaControlStateMerger()
        let state = merger.apply(try XCTUnwrap(MediaControlParser.parseStreamLine(#"{"type":"data","diff":false,"payload":{}}"#)))
        XCTAssertNil(NowPlayingInfo.from(mediaControlPayload: state))
    }

    func testRejectsGarbage() {
        XCTAssertNil(MediaControlParser.parseStreamLine(""))
        XCTAssertNil(MediaControlParser.parseStreamLine("not json"))
        XCTAssertNil(MediaControlParser.parseStreamLine(#"{"type":"error","payload":{}}"#))
        XCTAssertNil(MediaControlParser.parseGetOutput("null"))
    }

    func testArtworkBase64AndMicros() throws {
        let b64 = Data([1, 2, 3]).base64EncodedString()
        let payload: [String: JSONValue] = ["title": "T", "playing": true, "artworkData": .string(b64),
                                            "durationMicros": 3_000_000, "elapsedTimeMicros": 1_500_000, "timestampEpochMicros": 1_800_000_000_000_000]
        let info = try XCTUnwrap(NowPlayingInfo.from(mediaControlPayload: payload))
        XCTAssertEqual(info.artworkData, Data([1, 2, 3]))
        XCTAssertEqual(info.duration ?? 0, 3, accuracy: 0.0001)
        XCTAssertEqual(info.elapsed ?? 0, 1.5, accuracy: 0.0001)
        XCTAssertEqual(info.elapsedTimestamp.timeIntervalSince1970, 1_800_000_000, accuracy: 0.001)
    }

    func testAppleScriptParser() throws {
        let sep = String(AppleScriptNowPlayingParser.separator)
        let music = ["playing", "Low Tide", "Marina Vale", "Shore", "238.5", "61,5"].joined(separator: sep)
        let info = try XCTUnwrap(AppleScriptNowPlayingParser.parse(music, source: .appleMusic, bundleIdentifier: "com.apple.Music"))
        XCTAssertEqual(info.duration, 238.5)
        XCTAssertEqual(info.elapsed, 61.5)
        XCTAssertTrue(info.isPlaying)

        let spotify = ["paused", "Song", "Band", "LP", "200000", "10"].joined(separator: sep)
        let s = try XCTUnwrap(AppleScriptNowPlayingParser.parse(spotify, source: .spotify, bundleIdentifier: "com.spotify.client"))
        XCTAssertEqual(s.duration, 200)
        XCTAssertFalse(s.isPlaying)

        XCTAssertNil(AppleScriptNowPlayingParser.parse("stopped" + sep + sep + sep + sep + sep, source: .appleMusic, bundleIdentifier: "x"))
        XCTAssertNil(AppleScriptNowPlayingParser.parse("garbage", source: .appleMusic, bundleIdentifier: "x"))
    }
}
