import SwiftUI

/// Apple-style continuous-corner rectangle ("squircle").
///
/// `RoundedRectangle(style: .continuous)` already uses Apple's continuous
/// curvature, so this wraps it with an optional ratio-based radius that
/// matches app icons (≈22.37 % of the side).
public struct SquircleShape: Shape, InsettableShape {
    public var cornerRadius: CGFloat?
    public var ratio: CGFloat
    var insetAmount: CGFloat = 0

    /// - Parameters:
    ///   - cornerRadius: fixed radius; when nil, `ratio × min(width, height)` is used.
    ///   - ratio: radius ratio for icon-like shapes.
    public init(cornerRadius: CGFloat? = nil, ratio: CGFloat = DesignTokens.Radius.iconRatio) {
        self.cornerRadius = cornerRadius; self.ratio = ratio
    }

    public func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
        let radius = max(0, (cornerRadius ?? min(rect.width, rect.height) * ratio) - insetAmount)
        return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: r)
    }

    public func inset(by amount: CGFloat) -> SquircleShape {
        var s = self; s.insetAmount += amount; return s
    }
}
