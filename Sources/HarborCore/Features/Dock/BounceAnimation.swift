import Foundation

/// Icon bounce curves, as pure functions of elapsed time so they can be
/// driven by SwiftUI's `TimelineView` and unit tested.
///
/// Canvas ("Launching", Dock board): three decaying hops of 22, 13 and 6 pt for
/// a 60 pt icon, each 170 ms up and 170 ms down.
public enum BounceAnimation {
    public enum Style: Sendable { case launch, attention }

    /// Duration of one hop (170 ms up + 170 ms down).
    public static let period: TimeInterval = 0.34
    /// Hop heights as a fraction of the icon size (22, 13, 6 pt at 60 pt).
    public static let hopHeights: [Double] = [22.0 / 60, 13.0 / 60, 6.0 / 60]
    /// Attention bounces this many times, then rests.
    public static let attentionHops = 3

    /// Upward offset (points, ≥ 0) for an icon of size `iconSize` after `elapsed` seconds.
    /// - launch: repeats the three decaying hops while the app is launching.
    /// - attention: the three decaying hops once, then 0.
    public static func offset(elapsed: TimeInterval, iconSize: Double, style: Style) -> Double {
        guard elapsed > 0 else { return 0 }
        let hop = elapsed / period
        let index = Int(hop)
        if style == .attention && index >= attentionHops { return 0 }
        let phase = hop - floor(hop)
        // Parabolic arc 4p(1-p): starts and ends at rest, peaks mid-hop like gravity.
        let arc = 4 * phase * (1 - phase)
        return iconSize * hopHeights[index % hopHeights.count] * arc
    }

    /// Whether the animation has finished (attention only; launch runs until stopped).
    public static func isFinished(elapsed: TimeInterval, style: Style) -> Bool {
        style == .attention && elapsed >= period * Double(attentionHops)
    }

    /// Launch bounces always finish the current hop before stopping, so the
    /// icon lands instead of snapping. Returns when the stop should take effect.
    public static func landingTime(stopRequestedAt elapsed: TimeInterval) -> TimeInterval {
        guard elapsed > 0 else { return 0 }
        return ceil(elapsed / period) * period
    }
}
