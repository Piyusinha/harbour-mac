import Foundation

/// macOS-Dock-style magnification.
///
/// Each icon's scale depends on the pointer's distance from the icon's resting
/// centre with a raised-cosine falloff, so neighbours grow smoothly. Positions
/// are computed from *resting* centres to avoid feedback loops, then items are
/// re-packed left-to-right around the pointer so the row grows outward from it
/// (the hovered icon stays under the pointer).
public struct Magnification: Sendable {
    public var baseSize: Double
    public var amplitude: Double
    /// Influence radius, in multiples of `baseSize`.
    public var spread: Double

    public init(baseSize: Double, amplitude: Double, spread: Double = 2.6) {
        self.baseSize = baseSize; self.amplitude = amplitude; self.spread = spread
    }

    public init(baseSize: Double, level: MagnificationLevel) {
        self.init(baseSize: baseSize, amplitude: level.amplitude)
    }

    /// Scale for an item whose resting centre is `distance` points from the pointer.
    public func scale(distance: Double) -> Double {
        guard amplitude > 0 else { return 1 }
        let radius = spread * baseSize
        let d = abs(distance)
        guard d < radius else { return 1 }
        let t = (cos(Double.pi * d / radius) + 1) / 2
        return 1 + amplitude * t
    }

    /// Scales for a row of items given their resting centres.
    public func scales(centers: [Double], pointer: Double?) -> [Double] {
        guard let p = pointer else { return centers.map { _ in 1 } }
        return centers.map { scale(distance: $0 - p) }
    }

    /// Lays out magnified widths so that the item under the pointer stays put.
    /// - Parameters:
    ///   - widths: resting widths (widgets are not magnified: pass scale 1 for them via `magnifiable`).
    ///   - gap: spacing between items.
    ///   - pointer: pointer x in the row's coordinate space, or nil.
    /// - Returns: (offsets, scales, totalWidth). Offsets are the leading edges.
    public func layout(widths: [Double], magnifiable: [Bool], gap: Double, pointer: Double?) -> (offsets: [Double], scales: [Double], totalWidth: Double) {
        precondition(widths.count == magnifiable.count)
        var restingOffsets: [Double] = []
        var x = 0.0
        for w in widths { restingOffsets.append(x); x += w + gap }
        let restingTotal = max(0, x - gap)
        let centers = zip(restingOffsets, widths).map { $0 + $1 / 2 }
        let scales = zip(scales(centers: centers, pointer: pointer), magnifiable).map { $1 ? $0 : 1 }
        let grownWidths = zip(widths, scales).map { $0 * $1 }
        let grownTotal = grownWidths.reduce(0, +) + gap * Double(max(0, widths.count - 1))

        // Anchor: keep the pointer's relative position constant across growth.
        var offsets: [Double] = []
        var cx = 0.0
        for w in grownWidths { offsets.append(cx); cx += w + gap }
        if let p = pointer, restingTotal > 0 {
            let frac = (p / restingTotal).clamped(to: 0...1)
            let shift = (grownTotal - restingTotal) * frac
            offsets = offsets.map { $0 - shift }
        } else {
            let shift = (grownTotal - restingTotal) / 2
            offsets = offsets.map { $0 - shift }
        }
        return (offsets, scales, grownTotal)
    }
}
