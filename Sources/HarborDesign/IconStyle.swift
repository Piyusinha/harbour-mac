import SwiftUI
import HarborCore
import HarborSDK

/// Draws a dock icon in the chosen `DockIconStyle` (Settings › Appearance › Icon style).
///
/// macOS 26 offers tinted and clear icon variants only to the system; Harbor
/// approximates them from the full-colour icon: Tinted desaturates and washes
/// the icon with the dock tint, Clear desaturates and lets the glass show through.
public struct DockIconStyleModifier: ViewModifier {
    public var style: DockIconStyle
    public var tint: RGBAColor
    public var isDark: Bool

    public init(style: DockIconStyle, tint: RGBAColor, isDark: Bool) {
        self.style = style; self.tint = tint; self.isDark = isDark
    }

    @ViewBuilder public func body(content: Content) -> some View {
        switch style {
        case .standard:
            content
        case .tinted:
            content
                .saturation(0)
                .brightness(isDark ? -0.05 : 0.12)
                .colorMultiply(Color(rgba: tint.mixed(with: .white, amount: isDark ? 0.15 : 0.35)))
        case .clear:
            content
                .saturation(0)
                .brightness(isDark ? -0.1 : 0.22)
                .opacity(0.72)
        }
    }
}

public extension View {
    /// Applies a dock icon style; `.standard` leaves the view untouched.
    func dockIconStyle(_ style: DockIconStyle, tint: RGBAColor, isDark: Bool = false) -> some View {
        modifier(DockIconStyleModifier(style: style, tint: tint, isDark: isDark))
    }
}
