import SwiftUI
import HarborCore
import HarborSDK

/// Colours that depend on the dock material (values from the design canvas).
public struct MaterialPalette: Equatable {
    public var fill: Color
    public var border: Color
    public var divider: Color
    public var indicator: Color
    public var tooltipBackground: Color
    public var tooltipForeground: Color
    public var popoverBackground: Color
    public var popoverForeground: Color
    public var popoverSecondary: Color
    public var popoverBorder: Color
    public var popoverSeparator: Color
    public var link: Color
    /// Inner 1 pt highlight along the top of the dock slab and pop-ups.
    public var slabHighlight: Color { Color.white.opacity(0.65) }
    public var slabLowlight: Color { Color.white.opacity(0.18) }
    public var popoverHighlight: Color { Color.white.opacity(0.5) }
    /// Hairline ring inside tooltips.
    public var tooltipRim: Color { Color.white.opacity(0.4) }
    /// Whether light-on-dark (true) or dark-on-light content is used in pop-ups.
    public var isDark: Bool
    public var colorScheme: ColorScheme { isDark ? .dark : .light }
    /// Outline drawn around the slab with Increase Contrast.
    public var contrastRim: Color { isDark ? Color.white.opacity(0.5) : Color.black.opacity(0.35) }

    /// Increase Contrast: darker outline, stronger dividers and
    /// indicators. Kept separate from Reduce Transparency, which makes the slab opaque.
    public func withIncreasedContrast() -> MaterialPalette {
        var p = self
        p.border = contrastRim
        p.divider = isDark ? Color.white.opacity(0.45) : Color.black.opacity(0.35)
        p.indicator = isDark ? Color.white : Color.black.opacity(0.85)
        p.tooltipBackground = isDark ? Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255) : Color.white
        p.popoverBackground = isDark ? Color(red: 30 / 255, green: 30 / 255, blue: 34 / 255).opacity(0.95)
                                     : Color(red: 250 / 255, green: 250 / 255, blue: 252 / 255).opacity(0.95)
        p.popoverSecondary = isDark ? Color.white.opacity(0.8) : Color(red: 72 / 255, green: 72 / 255, blue: 74 / 255)
        return p
    }

    public static func forMaterial(_ material: DockMaterial, tint: RGBAColor = .systemBlue, opacity: Double = 1) -> MaterialPalette {
        let o = opacity.clamped(to: 0.2...1)
        let lightPop = material != .dark
        let fill: Color
        let border: Color, divider: Color, indicator: Color
        switch material {
        case .light:
            fill = Color.white.opacity(0.42 * o)
            border = Color.white.opacity(0.75); divider = Color.black.opacity(0.14); indicator = Color.black.opacity(0.6)
        case .dark:
            fill = Color(red: 22 / 255, green: 22 / 255, blue: 26 / 255).opacity(0.52 * o)
            border = Color.white.opacity(0.16); divider = Color.white.opacity(0.2); indicator = Color.white.opacity(0.85)
        case .clear:
            fill = Color.white.opacity(0.08 * o)
            border = Color.white.opacity(0.55); divider = Color.white.opacity(0.4); indicator = Color.white.opacity(0.9)
        case .tinted:
            fill = Color(rgba: tint.withAlpha(0.42 * o))
            border = Color.white.opacity(0.45); divider = Color.white.opacity(0.4); indicator = Color.white.opacity(0.9)
        }
        return MaterialPalette(
            fill: fill, border: border, divider: divider, indicator: indicator,
            tooltipBackground: lightPop ? Color.white.opacity(0.82) : Color(red: 40 / 255, green: 40 / 255, blue: 44 / 255).opacity(0.86),
            tooltipForeground: lightPop ? Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255) : .white,
            popoverBackground: lightPop ? Color(red: 250 / 255, green: 250 / 255, blue: 252 / 255).opacity(0.72) : Color(red: 30 / 255, green: 30 / 255, blue: 34 / 255).opacity(0.78),
            popoverForeground: lightPop ? Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255) : .white,
            popoverSecondary: lightPop ? Color(red: 108 / 255, green: 108 / 255, blue: 112 / 255) : Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255).opacity(0.64),
            popoverBorder: lightPop ? Color.white.opacity(0.8) : Color.white.opacity(0.14),
            popoverSeparator: lightPop ? Color.black.opacity(0.08) : Color.white.opacity(0.12),
            link: lightPop ? Color(red: 10 / 255, green: 108 / 255, blue: 1) : Color(red: 90 / 255, green: 176 / 255, blue: 1),
            isDark: !lightPop)
    }
}
