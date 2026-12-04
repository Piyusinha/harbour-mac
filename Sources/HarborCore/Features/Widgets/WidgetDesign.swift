import Foundation

/// Geometry and display rules taken from the approved design canvas
/// (`project/Widget.dc.html`). Pure so they can be tested on Linux.
public enum WidgetDesign {
    /// The canvas draws every widget at an 80 pt unit (S/M/L = 80/172/264 × 80).
    public static let canvasUnit: Double = 80
    /// `WidgetRenderInfo.scale` is relative to a 72 pt unit.
    public static let renderReferenceUnit: Double = 72

    /// Factor that turns a canvas measurement into points for a given
    /// `WidgetRenderInfo.scale` (unit / 72). At a 72 pt unit this is 0.9.
    public static func designScale(renderScale: Double) -> Double {
        guard renderScale.isFinite, renderScale > 0 else { return 1 }
        return renderScale * renderReferenceUnit / canvasUnit
    }

    /// Letter spacing in points for a CSS `letter-spacing` in em.
    public static func tracking(em: Double, fontSize: Double) -> Double { em * fontSize }

    /// Ring gauges are drawn in a 40-unit viewBox with r = 16, so the stroke
    /// path is 80 % of the box and the stroke width is `viewBoxStroke / 40`
    /// of the box.
    public struct Ring: Equatable, Sendable {
        public var pathDiameter: Double
        public var lineWidth: Double

        public init(box: Double, viewBoxStroke: Double) {
            let b = max(0, box)
            pathDiameter = b * 32 / 40
            lineWidth = b * max(0, viewBoxStroke) / 40
        }
    }

    /// The design maps CPU temperature to ring progress as `celsius × 1.2 %`
    /// (47 °C ≈ 56 %), clamped to 0...1.
    public static func temperatureRingFraction(celsius: Double?) -> Double {
        guard let c = celsius, c.isFinite else { return 0 }
        return min(1, max(0, c * 1.2 / 100))
    }

    /// Weather draws a night sky in the dark tone (as the canvas does) and
    /// also whenever it is actually night where the forecast is for.
    public static func weatherUsesNightSky(tone: WidgetTone, isDaylight: Bool) -> Bool {
        tone == .dark || !isDaylight
    }

    /// The design writes hourly labels as "8PM": drop the (narrow) space
    /// formatters put before the day period. "20" or "20 Uhr" stay as they are.
    public static func compactHourLabel(_ label: String) -> String {
        let spaces: Set<Character> = [" ", "\u{00A0}", "\u{202F}"]
        let chars = Array(label)
        var out = ""
        for (i, ch) in chars.enumerated() {
            if spaces.contains(ch), i + 1 < chars.count, chars[i + 1].isLetter, i > 0, chars[i - 1].isNumber {
                let rest = String(chars[(i + 1)...]).uppercased()
                if rest.hasPrefix("AM") || rest.hasPrefix("PM") || rest.hasPrefix("A.M.") || rest.hasPrefix("P.M.") { continue }
            }
            out.append(ch)
        }
        return out
    }

    /// Track length label for Now Playing: "3:58", or "–:––" when the player
    /// reports no duration (radio, live streams).
    public static func trackLength(_ seconds: TimeInterval?) -> String {
        guard let s = seconds, s.isFinite, s > 0 else { return "\u{2013}:\u{2013}\u{2013}" }
        return WidgetFormat.duration(s)
    }

    /// Medium/large weather subtitle: "Clear · H:21° L:12°"; the view falls back
    /// to the bare condition ("Mostly Sunny") when the long form doesn't fit.
    public static func weatherLine(condition: String, high: Double, low: Double, compact: Bool) -> String {
        let hiLo = "H:" + WidgetFormat.degrees(high) + " L:" + WidgetFormat.degrees(low)
        return compact ? hiLo : condition + " \u{00B7} " + hiLo
    }

    /// Two world clocks fit the large analog clock beside the local time.
    public static let maxWorldClocks = 2
}
