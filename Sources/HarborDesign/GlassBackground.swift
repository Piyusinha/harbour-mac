import SwiftUI
import AppKit
import HarborCore
import HarborSDK

/// The dock's Liquid Glass slab.
///
/// On macOS 26 it uses SwiftUI's native `glassEffect` (tinted per material);
/// on earlier systems an `NSVisualEffectView` blur plus a tinted fill, a top
/// specular highlight and a hairline rim approximate the same look. With
/// Reduce Transparency it becomes an opaque surface; with Increase Contrast
/// (Harbor's switch or the system's) the rim darkens and the fill thickens.
public struct GlassBackground: View {
    public var material: DockMaterial
    public var tint: RGBAColor
    public var opacity: Double
    public var cornerRadius: CGFloat
    public var reduceTransparency: Bool
    public var showsShadow: Bool
    public var increaseContrast: Bool

    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.colorSchemeContrast) private var systemContrast
    @Environment(\.harborAccessibility) private var options

    public init(material: DockMaterial, tint: RGBAColor, opacity: Double = 1, cornerRadius: CGFloat,
                reduceTransparency: Bool = false, showsShadow: Bool = true, increaseContrast: Bool = false) {
        self.material = material; self.tint = tint; self.opacity = opacity; self.cornerRadius = cornerRadius
        self.reduceTransparency = reduceTransparency; self.showsShadow = showsShadow
        self.increaseContrast = increaseContrast
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: cornerRadius, style: .continuous) }
    private var highContrast: Bool { increaseContrast || options.increaseContrast || systemContrast == .increased }
    private var solid: Bool { reduceTransparency || options.reduceTransparency || systemReduceTransparency }
    private var palette: MaterialPalette {
        // Increase Contrast ignores a see-through glass opacity setting.
        let p = MaterialPalette.forMaterial(material, tint: tint, opacity: highContrast ? 1 : opacity)
        return highContrast ? p.withIncreasedContrast() : p
    }

    public var body: some View {
        Group {
            if solid {
                shape.fill(solidColor)
                    .overlay(shape.strokeBorder(palette.isDark ? Color.white.opacity(highContrast ? 0.45 : 0.25)
                                                              : Color.black.opacity(highContrast ? 0.4 : 0.18), lineWidth: 1))
            } else {
                glass
                    .overlay {
                        if highContrast { shape.strokeBorder(palette.contrastRim, lineWidth: 1) }
                    }
            }
        }
        .shadow(color: showsShadow ? DesignTokens.Shadow.dock.color : .clear, radius: DesignTokens.Shadow.dock.radius, x: 0, y: DesignTokens.Shadow.dock.y)
        .shadow(color: showsShadow ? DesignTokens.Shadow.dockContact.color : .clear, radius: DesignTokens.Shadow.dockContact.radius,
                x: 0, y: DesignTokens.Shadow.dockContact.y)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var glass: some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            nativeGlass
        } else {
            fallbackGlass
        }
        #else
        fallbackGlass
        #endif
    }

    #if compiler(>=6.2)
    @available(macOS 26.0, *)
    private var nativeGlass: some View {
        let o = (highContrast ? 1 : opacity).clamped(to: 0.2...1)
        let glass: Glass
        switch material {
        case .clear: glass = .clear
        case .light: glass = .regular.tint(Color.white.opacity(0.28 * o))
        case .dark: glass = .regular.tint(Color.black.opacity(0.42 * o))
        case .tinted: glass = .regular.tint(Color(rgba: tint.withAlpha(0.5 * o)))
        }
        return Color.clear
            .glassEffect(glass, in: shape)
            .environment(\.colorScheme, material == .dark ? .dark : .light)
    }
    #endif

    private var fallbackGlass: some View {
        ZStack {
            VisualEffectBackground(material: material == .dark ? .hudWindow : .underWindowBackground,
                                   blendingMode: .behindWindow,
                                   appearanceName: material == .dark ? .darkAqua : .aqua)
                .opacity(material == .clear ? 0.55 : 1)
            shape.fill(palette.fill)
            // Specular highlight along the top edge (canvas: white 22 % → 0 at 38 %).
            LinearGradient(stops: [.init(color: Color.white.opacity(0.22), location: 0),
                                   .init(color: Color.white.opacity(0), location: 0.38)],
                           startPoint: .top, endPoint: .bottom)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(palette.border, lineWidth: 1))
        // Canvas: `inset 0 1px 0 white 65 %` on top and `inset 0 -1px 0 white 18 %` at the bottom.
        .overlay(shape.inset(by: 1).stroke(LinearGradient(stops: [.init(color: palette.slabHighlight, location: 0),
                                                                  .init(color: Color.white.opacity(0), location: 0.3),
                                                                  .init(color: Color.white.opacity(0), location: 0.7),
                                                                  .init(color: palette.slabLowlight, location: 1)],
                                                          startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }

    private var solidColor: Color {
        switch material {
        case .light, .clear: return Color(red: 0.96, green: 0.96, blue: 0.97)
        case .dark: return Color(red: 0.12, green: 0.12, blue: 0.14)
        case .tinted: return Color(rgba: tint.mixed(with: .black, amount: 0.2))
        }
    }
}
