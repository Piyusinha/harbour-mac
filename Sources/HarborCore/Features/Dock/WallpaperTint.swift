import Foundation

/// Picks a pleasant tint for Tinted glass from a (downsampled) wallpaper.
///
/// Pure and platform-neutral: the platform layer reads the desktop picture with
/// ImageIO, draws it into a small RGBA buffer (≈ 48 × 48) and hands the bytes here.
///
/// Algorithm (ideas from UIImageColors and node-vibrant, both MIT; independent code):
/// 1. Skip transparent pixels and near-black / near-white ones (all channels below
///    `blackCutoff` or above `whiteCutoff`), which carry no hue and would turn the
///    glass muddy grey.
/// 2. Bucket the rest into a coarse RGB histogram (`levels`³ buckets). Pixels near
///    the dock's edge count `edgeWeight` times, because that is what the glass sits on.
/// 3. Score each bucket by population, nudged towards colourful buckets
///    (`population × (1 + saturationWeight × saturation)`), like Vibrant's weighting.
/// 4. The winner is the mean of the actual pixels in that bucket (smooth, not a
///    posterised bucket centre).
/// 5. Polish for glass: boost HSL saturation a little (`saturationBoost`, capped) and
///    clamp HSL lightness into `lightnessRange` so white and dark labels stay legible.
///
/// Returns nil when nothing usable is left (all black/white/transparent): the
/// caller keeps the user's chosen tint.
public enum WallpaperTint {
    public struct Options: Hashable, Sendable {
        /// RGB components (0...255) at or below this on every channel count as black.
        public var blackCutoff: Int = 23
        /// RGB components at or above this on every channel count as white.
        public var whiteCutoff: Int = 232
        /// Pixels with alpha below this are ignored.
        public var minAlpha: Int = 128
        /// Histogram levels per channel (8 → 512 buckets).
        public var levels: Int = 8
        /// How much more colourful buckets are preferred (0 = pure population).
        public var saturationWeight: Double = 1.5
        /// Multiplier on HSL saturation of the result.
        public var saturationBoost: Double = 1.2
        /// Saturation never goes above this after the boost.
        public var maxSaturation: Double = 0.85
        /// HSL lightness of the result is clamped into this range.
        public var lightnessRange: ClosedRange<Double> = 0.32...0.62
        /// Weight of pixels in the band nearest the dock edge.
        public var edgeWeight: Int = 3
        /// Fraction of the image (from the dock edge) that counts as the band.
        public var edgeBand: Double = 0.25
        public init() {}
    }

    /// - Parameters:
    ///   - rgba: `width × height × 4` bytes, row-major from the top row, RGBA order
    ///     (straight or premultiplied alpha; wallpapers are opaque).
    ///   - edge: the screen edge the dock is on; that band is weighted up. nil = uniform.
    public static func color(rgba: [UInt8], width: Int, height: Int, edge: DockPosition? = .bottom,
                             options: Options = Options()) -> RGBAColor? {
        guard width > 0, height > 0, rgba.count >= width * height * 4 else { return nil }
        let levels = max(2, min(32, options.levels))
        let shift = Double(levels) / 256
        var count = [Int](repeating: 0, count: levels * levels * levels)
        var sumR = [Int](repeating: 0, count: count.count)
        var sumG = sumR, sumB = sumR
        let bandRows = max(1, Int((Double(height) * options.edgeBand).rounded()))
        let bandCols = max(1, Int((Double(width) * options.edgeBand).rounded()))

        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let r = Int(rgba[i]), g = Int(rgba[i + 1]), b = Int(rgba[i + 2]), a = Int(rgba[i + 3])
                guard a >= options.minAlpha else { continue }
                if r <= options.blackCutoff && g <= options.blackCutoff && b <= options.blackCutoff { continue }
                if r >= options.whiteCutoff && g >= options.whiteCutoff && b >= options.whiteCutoff { continue }
                let inBand: Bool
                switch edge {
                case .bottom?: inBand = y >= height - bandRows
                case .left?: inBand = x < bandCols
                case .right?: inBand = x >= width - bandCols
                case nil: inBand = false
                }
                let w = inBand ? max(1, options.edgeWeight) : 1
                let key = (Int(Double(r) * shift) * levels + Int(Double(g) * shift)) * levels + Int(Double(b) * shift)
                count[key] += w
                sumR[key] += r * w; sumG[key] += g * w; sumB[key] += b * w
            }
        }

        var best = -1
        var bestScore = 0.0
        for key in count.indices where count[key] > 0 {
            let n = Double(count[key])
            let mean = RGBAColor(red: Double(sumR[key]) / n / 255, green: Double(sumG[key]) / n / 255, blue: Double(sumB[key]) / n / 255)
            let score = n * (1 + options.saturationWeight * HSL(mean).saturation)
            if score > bestScore { bestScore = score; best = key }
        }
        guard best >= 0 else { return nil }
        let n = Double(count[best])
        let mean = RGBAColor(red: Double(sumR[best]) / n / 255, green: Double(sumG[best]) / n / 255, blue: Double(sumB[best]) / n / 255)
        return polished(mean, options: options)
    }

    /// Saturation boost and lightness clamp for legibility on glass.
    public static func polished(_ color: RGBAColor, options: Options = Options()) -> RGBAColor {
        var hsl = HSL(color)
        hsl.saturation = min(options.maxSaturation, max(hsl.saturation, hsl.saturation * options.saturationBoost))
        hsl.lightness = hsl.lightness.clamped(to: options.lightnessRange)
        return hsl.rgb
    }

    /// Hue/saturation/lightness, all 0...1.
    public struct HSL: Hashable, Sendable {
        public var hue: Double
        public var saturation: Double
        public var lightness: Double

        public init(hue: Double, saturation: Double, lightness: Double) {
            self.hue = hue; self.saturation = saturation; self.lightness = lightness
        }

        public init(_ c: RGBAColor) {
            let mx = max(c.red, c.green, c.blue), mn = min(c.red, c.green, c.blue)
            let l = (mx + mn) / 2
            let d = mx - mn
            guard d > 1e-9 else { self.init(hue: 0, saturation: 0, lightness: l); return }
            let s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
            var h: Double
            if mx == c.red { h = (c.green - c.blue) / d + (c.green < c.blue ? 6 : 0) }
            else if mx == c.green { h = (c.blue - c.red) / d + 2 }
            else { h = (c.red - c.green) / d + 4 }
            h /= 6
            self.init(hue: h, saturation: s, lightness: l)
        }

        public var rgb: RGBAColor {
            let s = saturation.clamped(to: 0...1), l = lightness.clamped(to: 0...1)
            guard s > 1e-9 else { return RGBAColor(red: l, green: l, blue: l) }
            let q = l < 0.5 ? l * (1 + s) : l + s - l * s
            let p = 2 * l - q
            func channel(_ t0: Double) -> Double {
                var t = t0
                if t < 0 { t += 1 }
                if t > 1 { t -= 1 }
                if t < 1.0 / 6 { return p + (q - p) * 6 * t }
                if t < 0.5 { return q }
                if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
                return p
            }
            return RGBAColor(red: channel(hue + 1.0 / 3), green: channel(hue), blue: channel(hue - 1.0 / 3))
        }
    }
}

extension DockAppearance {
    /// Whether the wallpaper colour replaces `tint` when drawing (Tinted + the toggle).
    public var usesWallpaperTint: Bool { matchWallpaperTint && material == .tinted }

    /// A copy whose tint is the wallpaper colour when `usesWallpaperTint` and a
    /// colour is known; otherwise unchanged. For drawing only, never for saving.
    public func applyingWallpaperTint(_ wallpaper: RGBAColor?) -> DockAppearance {
        guard usesWallpaperTint, let wallpaper else { return self }
        var copy = self
        copy.tint = wallpaper.withAlpha(tint.alpha)
        return copy
    }
}

extension HarborSettings {
    /// Whether the main look or any Space's own look draws with the wallpaper tint.
    public var usesWallpaperTint: Bool {
        appearance.usesWallpaperTint || spaces.contains { $0.appearanceOverride?.usesWallpaperTint == true }
    }
}

/// Decides when the wallpaper must be sampled again. A cheap check (image URL and
/// file modification date per screen) runs on Space changes, screen changes, wake
/// and every few minutes; only a changed key costs a decode.
public struct WallpaperSampleKey: Hashable, Sendable {
    public var screenID: String
    public var imagePath: String
    public var modified: Date?
    public init(screenID: String, imagePath: String, modified: Date?) {
        self.screenID = screenID; self.imagePath = imagePath; self.modified = modified
    }
}

public struct WallpaperTintCache: Sendable {
    public private(set) var keys: [String: WallpaperSampleKey] = [:]
    public private(set) var colors: [String: RGBAColor] = [:]
    public init() {}

    /// Seconds between the periodic cheap checks (wallpaper-change notifications are unreliable).
    public static let recheckInterval: TimeInterval = 180

    /// True when `key` differs from what was sampled for its screen.
    public func needsSample(_ key: WallpaperSampleKey) -> Bool { keys[key.screenID] != key }

    /// Stores a sample (nil colour = nothing usable; the user's tint is used).
    public mutating func store(_ key: WallpaperSampleKey, color: RGBAColor?) {
        keys[key.screenID] = key
        colors[key.screenID] = color
    }

    /// Drops screens that are gone. Returns true if anything was removed.
    @discardableResult
    public mutating func retain(screens: Set<String>) -> Bool {
        let before = keys.count + colors.count
        keys = keys.filter { screens.contains($0.key) }
        colors = colors.filter { screens.contains($0.key) }
        return keys.count + colors.count != before
    }
}
