import Foundation

/// WCAG 2.x contrast for text drawn on translucent glass.
///
/// Glass has no fixed colour: what ends up behind a glyph is the wallpaper (or a
/// window) seen through every translucent layer. `worstCaseRatio` therefore
/// flattens the layers over a sweep of neutral backdrops, from black to white,
/// and reports the lowest ratio. The sweep is conservative for the blur Harbor
/// draws below its fills (a blur only averages the backdrop, it never makes it
/// brighter than white or darker than black), and it ignores saturated hues,
/// whose luminance always lies inside the same black-to-white range.
public enum ContrastMath {
    /// WCAG AA for body text (anything under 18 pt, or 14 pt bold).
    public static let minimumTextContrast = 4.5
    /// WCAG AA for large text and for non-text UI parts (rings, outlines).
    public static let minimumLargeTextContrast = 3.0

    /// Neutral backdrops from black to white, in 1/16 steps.
    public static let backdropSweep: [RGBAColor] = (0...16).map { i in
        let v = Double(i) / 16
        return RGBAColor(red: v, green: v, blue: v)
    }

    /// Contrast ratio of two opaque colours, 1...21 (alpha is ignored).
    public static func ratio(_ a: RGBAColor, _ b: RGBAColor) -> Double {
        let la = a.luminance, lb = b.luminance
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// `top` drawn over an opaque `bottom` ("source over", in sRGB like the compositor).
    public static func composite(_ top: RGBAColor, over bottom: RGBAColor) -> RGBAColor {
        let a = top.alpha
        return RGBAColor(red: top.red * a + bottom.red * (1 - a),
                         green: top.green * a + bottom.green * (1 - a),
                         blue: top.blue * a + bottom.blue * (1 - a))
    }

    /// Layers (bottom first) flattened over an opaque backdrop.
    public static func flatten(_ layers: [RGBAColor], over backdrop: RGBAColor) -> RGBAColor {
        layers.reduce(RGBAColor(red: backdrop.red, green: backdrop.green, blue: backdrop.blue)) { composite($1, over: $0) }
    }

    /// The lowest contrast of `text` (which may itself be translucent) on `layers`
    /// over any of `backdrops`.
    public static func worstCaseRatio(text: RGBAColor, layers: [RGBAColor], backdrops: [RGBAColor] = backdropSweep) -> Double {
        backdrops.map { backdrop -> Double in
            let background = flatten(layers, over: backdrop)
            return ratio(composite(text, over: background), background)
        }.min() ?? 1
    }

    /// The least opacity of `scrim` that gives every colour in `texts` at least
    /// `target` against any backdrop. The scrim goes on top of `layers`, or under
    /// them with `scrimBelow` (a smoke layer under a glass highlight). Nil when
    /// even an opaque scrim isn't enough.
    public static func minimumScrim(texts: [RGBAColor], layers: [RGBAColor], scrim: RGBAColor = .black,
                                    scrimBelow: Bool = false, target: Double = minimumTextContrast) -> Double? {
        func passes(_ alpha: Double) -> Bool {
            let stack = scrimBelow ? [scrim.withAlpha(alpha)] + layers : layers + [scrim.withAlpha(alpha)]
            return texts.allSatisfy { worstCaseRatio(text: $0, layers: stack) >= target }
        }
        if passes(0) { return 0 }
        guard passes(1) else { return nil }
        var lo = 0.0, hi = 1.0
        for _ in 0..<24 {
            let mid = (lo + hi) / 2
            if passes(mid) { hi = mid } else { lo = mid }
        }
        return (hi * 1000).rounded(.up) / 1000
    }

    /// The least amount of black to mix into an opaque `fill` so `text` reaches
    /// `target` on it (0 when it already does). Keeps the hue of status pills,
    /// badges and colourful widgets while making white text legible.
    public static func darkening(of fill: RGBAColor, forText text: RGBAColor = .white,
                                 target: Double = minimumTextContrast) -> Double {
        func passes(_ t: Double) -> Bool {
            let bg = fill.mixed(with: .black, amount: t).withAlpha(1)
            return ratio(composite(text, over: bg), bg) >= target
        }
        if passes(0) { return 0 }
        var lo = 0.0, hi = 1.0
        for _ in 0..<24 {
            let mid = (lo + hi) / 2
            if passes(mid) { hi = mid } else { lo = mid }
        }
        return (hi * 1000).rounded(.up) / 1000
    }

    /// `fill` darkened just enough for `text` (see `darkening(of:forText:target:)`).
    public static func legibleFill(_ fill: RGBAColor, forText text: RGBAColor = .white,
                                   target: Double = minimumTextContrast) -> RGBAColor {
        let t = darkening(of: fill, forText: text, target: target)
        return t == 0 ? fill : fill.mixed(with: .black, amount: t).withAlpha(fill.alpha)
    }
}

/// Colours behind widget text in the Glass and Colourful tones, adjusted so
/// the white text the design uses stays at 4.5:1 or better.
public enum WidgetToneLegibility {
    /// Primary and secondary text in the Glass/Colourful tones (`WidgetPalette`).
    /// (0.72 white is `WidgetRenderInfo.secondary`, used by extension widgets.)
    public static let glassTexts: [RGBAColor] = [.white, RGBAColor.white.withAlpha(0.8), RGBAColor.white.withAlpha(0.72)]

    /// Glass-tone tile layers under the smoke scrim (bottom first): the 16 % white
    /// fill and the top of the 22 % specular gradient (`WidgetToneBackground`). The dock slab under
    /// the tile is left out: its fill is at most as bright as white, which the
    /// backdrop sweep already covers.
    public static let glassLayers: [RGBAColor] = [RGBAColor.white.withAlpha(0.16), RGBAColor.white.withAlpha(0.22)]

    /// Opacity of the black smoke layer under Glass-tone widget content. Over a
    /// dark wallpaper it is barely visible; over a white one it is what keeps
    /// white text readable.
    public static let glassScrimOpacity: Double =
        ContrastMath.minimumScrim(texts: glassTexts, layers: glassLayers) ?? 0.75

    /// The Colourful tone's gradient stops for an accent, darkened together when
    /// white text would fall under 4.5:1 on the lighter (top) stop.
    public static func colorfulStops(accent: RGBAColor) -> (top: RGBAColor, bottom: RGBAColor) {
        let top = accent.mixed(with: .white, amount: 0.12).withAlpha(1)
        let bottom = accent.mixed(with: .black, amount: 0.22).withAlpha(1)
        // The translucent secondary texts are the stricter ones.
        let t = glassTexts.map { ContrastMath.darkening(of: top, forText: $0) }.max() ?? 0
        guard t > 0 else { return (top, bottom) }
        return (top.mixed(with: .black, amount: t), bottom.mixed(with: .black, amount: t))
    }
}
