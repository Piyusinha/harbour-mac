import XCTest
@testable import HarborCore

final class WidgetPetTests: XCTestCase {
    var cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    func makeBrain(_ now: Date, seed: UInt64 = 42) -> PixelPetBrain {
        var b = PixelPetBrain(state: PetState(now: now), seed: seed)
        b.calendar = cal
        return b
    }

    func testMoodPriorities() {
        let noon = date("2026-12-04T12:00:00Z")
        let b = makeBrain(noon)
        XCTAssertEqual(b.mood(for: PetInputs(), now: noon), .happy)
        XCTAssertEqual(b.mood(for: PetInputs(isMusicPlaying: true), now: noon), .dancing)
        XCTAssertEqual(b.mood(for: PetInputs(cpuLoad: 0.95, isMusicPlaying: true), now: noon), .stressed)
        XCTAssertEqual(b.mood(for: PetInputs(idleSeconds: 3600), now: noon), .sleeping)
        XCTAssertEqual(b.mood(for: PetInputs(), now: date("2026-12-04T03:00:00Z")), .sleeping)
        XCTAssertEqual(b.mood(for: PetInputs(), now: date("2026-12-04T23:00:00Z")), .sleepy)
    }

    func testHungerAndFeeding() {
        let t0 = date("2026-12-04T09:00:00Z")
        var b = makeBrain(t0)
        b.step(inputs: PetInputs(), now: t0 + 8 * 3600)
        XCTAssertEqual(b.state.mood, .hungry)
        b.feed(now: t0 + 8 * 3600)
        XCTAssertEqual(b.state.snacks, 1)
        b.step(inputs: PetInputs(), now: t0 + 8 * 3600 + 1)
        XCTAssertEqual(b.state.activity, .eat)
        b.step(inputs: PetInputs(), now: t0 + 8 * 3600 + 5)
        XCTAssertNotEqual(b.state.mood, .eating)
        XCTAssertEqual(b.state.statusText.hasSuffix("1 snack"), true)
    }

    func testDeterministicAndBounded() {
        let t0 = date("2026-12-04T12:00:00Z")
        var a = makeBrain(t0, seed: 7), b = makeBrain(t0, seed: 7)
        for i in 1...200 {
            a.step(inputs: PetInputs(), now: t0 + Double(i))
            b.step(inputs: PetInputs(), now: t0 + Double(i))
            XCTAssertTrue((0...1).contains(a.state.x))
        }
        XCTAssertEqual(a, b)
    }

    func testCodableRoundTrip() throws {
        var b = makeBrain(date("2026-12-04T12:00:00Z"))
        b.feed(now: date("2026-12-04T12:00:00Z"))
        let data = try JSONEncoder().encode(b)
        let back = try JSONDecoder().decode(PixelPetBrain.self, from: data)
        XCTAssertEqual(back.state, b.state)
    }

    func testSpritesAreRectangular() {
        for activity in [PetActivity.idle, .walk, .dance, .sleep, .eat, .sweat] {
            for frame in 0..<2 {
                let g = PetSprites.grid(activity: activity, frame: frame)
                XCTAssertEqual(g.count, 9, "\(activity)")
                XCTAssertTrue(g.allSatisfy { $0.count == PetSprites.width }, "\(activity) frame \(frame)")
            }
        }
    }
}
