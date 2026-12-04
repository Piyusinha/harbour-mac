import XCTest
@testable import HarborCore

final class DockWallpaperTintTests: XCTestCase {
    /// A width × height RGBA buffer filled by a closure (x, y) → (r, g, b, a).
    private func image(_ w: Int, _ h: Int, _ f: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(w * h * 4)
        for y in 0..<h { for x in 0..<w { let p = f(x, y); out += [p.0, p.1, p.2, p.3] } }
        return out
    }

    private func hsl(_ c: RGBAColor) -> WallpaperTint.HSL { WallpaperTint.HSL(c) }

    func testSolidColourKeepsHue() throws {
        let px = image(16, 16) { _, _ in (40, 110, 200, 255) }
        let c = try XCTUnwrap(WallpaperTint.color(rgba: px, width: 16, height: 16))
        let source = hsl(RGBAColor(red: 40 / 255, green: 110 / 255, blue: 200 / 255))
        XCTAssertEqual(hsl(c).hue, source.hue, accuracy: 0.01)
        XCTAssertGreaterThan(c.blue, c.red)
    }

    func testIgnoresNearBlackAndNearWhite() throws {
        // 70 % black, 20 % white, 10 % orange: the orange wins.
        let px = image(10, 10) { x, y in
            let i = y * 10 + x
            if i < 70 { return (5, 5, 8, 255) }
            if i < 90 { return (250, 250, 248, 255) }
            return (230, 120, 30, 255)
        }
        let c = try XCTUnwrap(WallpaperTint.color(rgba: px, width: 10, height: 10, edge: nil))
        XCTAssertGreaterThan(c.red, c.blue)
        XCTAssertEqual(hsl(c).hue, hsl(RGBAColor(red: 230 / 255, green: 120 / 255, blue: 30 / 255)).hue, accuracy: 0.02)
    }

    func testAllBlackWhiteOrTransparentGivesNil() {
        let bw = image(8, 8) { x, _ in x % 2 == 0 ? (0, 0, 0, 255) : (255, 255, 255, 255) }
        XCTAssertNil(WallpaperTint.color(rgba: bw, width: 8, height: 8))
        let clear = image(8, 8) { _, _ in (200, 30, 30, 0) }
        XCTAssertNil(WallpaperTint.color(rgba: clear, width: 8, height: 8))
        XCTAssertNil(WallpaperTint.color(rgba: [], width: 0, height: 0))
        XCTAssertNil(WallpaperTint.color(rgba: [1, 2, 3], width: 4, height: 4))
    }

    func testDominantBeatsMinority() throws {
        // 75 % muted teal, 25 % red: teal wins despite red being more saturated.
        let px = image(20, 20) { _, y in y < 15 ? (60, 140, 140, 255) : (220, 40, 40, 255) }
        let c = try XCTUnwrap(WallpaperTint.color(rgba: px, width: 20, height: 20, edge: nil))
        XCTAssertGreaterThan(c.green, c.red)
    }

    func testSaturationPreferenceBreaksNearTies() throws {
        // 52 % grey-ish, 48 % vivid blue: saturation weighting picks the blue.
        let px = image(10, 10) { x, y in (y * 10 + x) < 52 ? (120, 125, 130, 255) : (20, 90, 230, 255) }
        let c = try XCTUnwrap(WallpaperTint.color(rgba: px, width: 10, height: 10, edge: nil))
        XCTAssertGreaterThan(c.blue, c.red + 0.2)
    }

    func testDockEdgeBandIsWeighted() throws {
        // Top 60 % purple, bottom 40 % green. Uniform: purple. Dock at the bottom: green.
        let px = image(10, 10) { _, y in y < 6 ? (120, 60, 180, 255) : (40, 170, 80, 255) }
        let uniform = try XCTUnwrap(WallpaperTint.color(rgba: px, width: 10, height: 10, edge: nil))
        XCTAssertGreaterThan(uniform.blue, uniform.green)
        var opts = WallpaperTint.Options()
        opts.edgeBand = 0.4
        let bottom = try XCTUnwrap(WallpaperTint.color(rgba: px, width: 10, height: 10, edge: .bottom, options: opts))
        XCTAssertGreaterThan(bottom.green, bottom.blue)
        // Left dock: the band is the left columns, which are mixed like the rest → purple again.
        let left = try XCTUnwrap(WallpaperTint.color(rgba: px, width: 10, height: 10, edge: .left, options: opts))
        XCTAssertGreaterThan(left.blue, left.green)
    }

    func testLightnessIsClampedForLegibility() throws {
        let opts = WallpaperTint.Options()
        let pale = try XCTUnwrap(WallpaperTint.color(rgba: image(4, 4) { _, _ in (225, 210, 228, 255) }, width: 4, height: 4))
        XCTAssertLessThanOrEqual(hsl(pale).lightness, opts.lightnessRange.upperBound + 0.005)
        let deep = try XCTUnwrap(WallpaperTint.color(rgba: image(4, 4) { _, _ in (10, 20, 60, 255) }, width: 4, height: 4))
        XCTAssertGreaterThanOrEqual(hsl(deep).lightness, opts.lightnessRange.lowerBound - 0.005)
    }

    func testSaturationBoostedButCapped() {
        let muted = RGBAColor(red: 0.45, green: 0.5, blue: 0.6)
        let out = WallpaperTint.polished(muted)
        XCTAssertGreaterThan(hsl(out).saturation, hsl(muted).saturation)
        let vivid = WallpaperTint.polished(RGBAColor(red: 1, green: 0, blue: 0))
        XCTAssertLessThanOrEqual(hsl(vivid).saturation, WallpaperTint.Options().maxSaturation + 0.005)
        let grey = WallpaperTint.polished(RGBAColor(red: 0.5, green: 0.5, blue: 0.5))
        XCTAssertEqual(hsl(grey).saturation, 0, accuracy: 0.001)
    }

    func testHSLRoundTrip() {
        for c in [RGBAColor.systemBlue, .systemPink, .systemGreen, .systemYellow, RGBAColor(red: 0.2, green: 0.4, blue: 0.3)] {
            let back = hsl(c).rgb
            XCTAssertEqual(back.red, c.red, accuracy: 0.002)
            XCTAssertEqual(back.green, c.green, accuracy: 0.002)
            XCTAssertEqual(back.blue, c.blue, accuracy: 0.002)
        }
    }

    func testAppearanceApplyingWallpaperTint() {
        let wall = RGBAColor(red: 0.2, green: 0.5, blue: 0.4)
        var a = DockAppearance(material: .tinted, tint: .systemPink, matchWallpaperTint: true)
        XCTAssertTrue(a.usesWallpaperTint)
        XCTAssertEqual(a.applyingWallpaperTint(wall).tint, wall)
        XCTAssertEqual(a.applyingWallpaperTint(nil).tint, .systemPink)
        a.material = .dark
        XCTAssertFalse(a.usesWallpaperTint)
        XCTAssertEqual(a.applyingWallpaperTint(wall).tint, .systemPink)
        a.material = .tinted; a.matchWallpaperTint = false
        XCTAssertEqual(a.applyingWallpaperTint(wall), a)
    }

    func testCacheNeedsSampleOnlyWhenKeyChanges() {
        var cache = WallpaperTintCache()
        let d = Date(timeIntervalSince1970: 100)
        let key = WallpaperSampleKey(screenID: "A", imagePath: "/p/one.heic", modified: d)
        XCTAssertTrue(cache.needsSample(key))
        cache.store(key, color: .systemBlue)
        XCTAssertFalse(cache.needsSample(key))
        XCTAssertTrue(cache.needsSample(WallpaperSampleKey(screenID: "A", imagePath: "/p/two.heic", modified: d)))
        XCTAssertTrue(cache.needsSample(WallpaperSampleKey(screenID: "A", imagePath: "/p/one.heic", modified: Date(timeIntervalSince1970: 200))))
        XCTAssertTrue(cache.needsSample(WallpaperSampleKey(screenID: "B", imagePath: "/p/one.heic", modified: d)))
        cache.store(WallpaperSampleKey(screenID: "B", imagePath: "/x", modified: nil), color: nil)
        XCTAssertEqual(cache.colors["A"], .systemBlue)
        XCTAssertTrue(cache.retain(screens: ["B"]))
        XCTAssertNil(cache.colors["A"])
        XCTAssertFalse(cache.retain(screens: ["B"]))
    }
}
