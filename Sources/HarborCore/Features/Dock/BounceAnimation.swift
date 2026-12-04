import Foundation

/// Icon bounce curves, as pure functions of elapsed time so they can be
/// driven by SwiftUI's `TimelineView` and unit tested.
public enum BounceAnimation {
    public enum Style: Sendable { case launch, attention }

    /// Duration of one hop.
    public static let period: TimeInterval = 0.62
    /// Attention bounces this many times, then rests.
    public static let attentionHops = 3

    /// Upward offset (points, ≥ 0) for an icon of size `iconSize` after `elapsed` seconds.
    /// - launch: hops continuously at a fixed height while the app is launching.
    /// - attention: three hops with decreasing height, then 0.
    public static func offset(elapsed: TimeInterval, iconSize: Double, style: Style) -> Double {
        guard elapsed > 0 else { return 0 }
        let height = iconSize * 0.42
        let hop = elapsed / period
        let phase = hop - floor(hop)
        // Parabolic arc 4p(1-p): starts and ends at rest, peaks mid-hop like gravity.
        let arc = 4 * phase * (1 - phase)
        switch style {
        case .launch:
            return height * arc
        case .attention:
            let index = Int(hop)
            guard index < attentionHops else { return 0 }
            let damping = pow(0.62, Double(index))
            return height * 1.15 * damping * arc
        }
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
