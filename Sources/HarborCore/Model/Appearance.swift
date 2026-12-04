import Foundation

/// The dock's glass material, after macOS 26 "Liquid Glass".
public enum DockMaterial: String, Codable, CaseIterable, Hashable, Sendable {
    case light, dark, clear, tinted

    public var displayName: String {
        switch self { case .light: return "Light"; case .dark: return "Dark"; case .clear: return "Clear"; case .tinted: return "Tinted" }
    }
}

/// How widgets are drawn.
public enum WidgetTone: String, Codable, CaseIterable, Hashable, Sendable {
    /// Follow the dock material (light → light, dark → dark, clear/tinted → glass).
    case automatic
    case light, dark, glass, colorful

    public func resolved(for material: DockMaterial) -> WidgetTone {
        guard self == .automatic else { return self }
        switch material { case .light: return .light; case .dark: return .dark; case .clear, .tinted: return .glass }
    }
}

public enum MagnificationLevel: String, Codable, CaseIterable, Hashable, Sendable {
    case off, small, medium, large

    /// Peak extra scale added to the hovered icon (macOS Dock style).
    public var amplitude: Double {
        switch self { case .off: return 0; case .small: return 0.35; case .medium: return 0.55; case .large: return 0.72 }
    }
}

public enum RunningIndicatorStyle: String, Codable, CaseIterable, Hashable, Sendable {
    case dot, line, glow, none
}

public enum DockPosition: String, Codable, CaseIterable, Hashable, Sendable {
    case bottom, left, right
    public var isVertical: Bool { self != .bottom }
}

public enum RowMode: String, Codable, CaseIterable, Hashable, Sendable {
    case one, two
    public var rowCount: Int { self == .one ? 1 : 2 }
}

/// How app icons are drawn in the dock (Settings › Appearance › Icon style).
public enum DockIconStyle: String, Codable, CaseIterable, Hashable, Sendable {
    /// Full-colour icons as the apps ship them.
    case standard = "default"
    /// Monochrome icons washed with the dock tint (macOS 26 "tinted").
    case tinted
    /// Monochrome, see-through icons (macOS 26 "clear").
    case clear

    public var displayName: String {
        switch self { case .standard: return "Default"; case .tinted: return "Tinted"; case .clear: return "Clear" }
    }
}

/// How the dock slab's corners relate to the widgets inside it.
public enum DockCornerStyle: String, Codable, CaseIterable, Hashable, Sendable {
    /// Slab radius = widget radius + padding, so the curves share a centre (the design).
    case concentric
    /// Slab and widgets use the same radius.
    case uniform
    /// Small, tight corners.
    case compact

    public var displayName: String {
        switch self { case .concentric: return "Concentric"; case .uniform: return "Uniform"; case .compact: return "Compact" }
    }
}

/// Everything about how the dock looks.
public struct DockAppearance: Codable, Hashable, Sendable {
    public var material: DockMaterial
    public var tint: RGBAColor
    /// Opacity multiplier for the glass fill, 0.2...1.
    public var glassOpacity: Double
    public var iconSize: Double
    public var magnification: MagnificationLevel
    public var widgetTone: WidgetTone
    public var runningIndicator: RunningIndicatorStyle
    public var showLabelsOnHover: Bool
    public var showBadges: Bool
    public var showDividers: Bool
    /// Tinted glass takes the wallpaper's colour on each display (`WallpaperTint`,
    /// sampled by the app shell's `WallpaperTintObserver`); `tint` is the fallback.
    public var matchWallpaperTint: Bool
    /// Solid, opaque slab instead of glass.
    public var reduceTransparency: Bool
    /// Darker outlines, stronger dividers and a more opaque fill (separate from `reduceTransparency`).
    public var increaseContrast: Bool
    /// Switch between the Light and Dark materials with the system appearance.
    /// Only affects `.light` / `.dark`; Clear and Tinted stay as chosen.
    public var followSystemAppearance: Bool
    public var iconStyle: DockIconStyle
    public var cornerStyle: DockCornerStyle
    /// Widget row height as a multiple of the icon size in two-row docks (canvas: 1.2).
    public var widgetRowHeight: Double

    public init(material: DockMaterial = .light, tint: RGBAColor = .systemBlue, glassOpacity: Double = 1,
                iconSize: Double = 60, magnification: MagnificationLevel = .large, widgetTone: WidgetTone = .automatic,
                runningIndicator: RunningIndicatorStyle = .dot, showLabelsOnHover: Bool = true, showBadges: Bool = true,
                showDividers: Bool = true, matchWallpaperTint: Bool = false, reduceTransparency: Bool = false,
                increaseContrast: Bool = false, followSystemAppearance: Bool = false, iconStyle: DockIconStyle = .standard,
                cornerStyle: DockCornerStyle = .concentric, widgetRowHeight: Double = DockAppearance.defaultWidgetRowHeight) {
        self.material = material; self.tint = tint; self.glassOpacity = glassOpacity
        self.iconSize = iconSize; self.magnification = magnification; self.widgetTone = widgetTone
        self.runningIndicator = runningIndicator; self.showLabelsOnHover = showLabelsOnHover
        self.showBadges = showBadges; self.showDividers = showDividers
        self.matchWallpaperTint = matchWallpaperTint; self.reduceTransparency = reduceTransparency
        self.increaseContrast = increaseContrast; self.followSystemAppearance = followSystemAppearance
        self.iconStyle = iconStyle; self.cornerStyle = cornerStyle; self.widgetRowHeight = widgetRowHeight
    }

    public static let iconSizeRange: ClosedRange<Double> = 32...112
    public static let widgetRowHeightRange: ClosedRange<Double> = 1.0...1.6
    public static let defaultWidgetRowHeight: Double = 1.2
    public static let `default` = DockAppearance()

    /// The material actually drawn: with `followSystemAppearance`, Light and
    /// Dark follow the system; Clear and Tinted are left alone.
    public func resolvedMaterial(systemIsDark: Bool) -> DockMaterial {
        guard followSystemAppearance, material == .light || material == .dark else { return material }
        return systemIsDark ? .dark : .light
    }

    /// A copy with the material resolved for the system appearance (for drawing, never for saving).
    public func resolved(systemIsDark: Bool) -> DockAppearance {
        var copy = self
        copy.material = resolvedMaterial(systemIsDark: systemIsDark)
        return copy
    }
}

// Decoding tolerates missing keys (older files) and ignores unknown ones (newer
// files); every default matches the memberwise initialiser. Encoding stays synthesized.
extension DockAppearance {
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = DockAppearance()
        material = try c.decodeIfPresent(DockMaterial.self, forKey: .material) ?? d.material
        tint = try c.decodeIfPresent(RGBAColor.self, forKey: .tint) ?? d.tint
        glassOpacity = try c.decodeIfPresent(Double.self, forKey: .glassOpacity) ?? d.glassOpacity
        iconSize = try c.decodeIfPresent(Double.self, forKey: .iconSize) ?? d.iconSize
        magnification = try c.decodeIfPresent(MagnificationLevel.self, forKey: .magnification) ?? d.magnification
        widgetTone = try c.decodeIfPresent(WidgetTone.self, forKey: .widgetTone) ?? d.widgetTone
        runningIndicator = try c.decodeIfPresent(RunningIndicatorStyle.self, forKey: .runningIndicator) ?? d.runningIndicator
        showLabelsOnHover = try c.decodeIfPresent(Bool.self, forKey: .showLabelsOnHover) ?? d.showLabelsOnHover
        showBadges = try c.decodeIfPresent(Bool.self, forKey: .showBadges) ?? d.showBadges
        showDividers = try c.decodeIfPresent(Bool.self, forKey: .showDividers) ?? d.showDividers
        matchWallpaperTint = try c.decodeIfPresent(Bool.self, forKey: .matchWallpaperTint) ?? d.matchWallpaperTint
        reduceTransparency = try c.decodeIfPresent(Bool.self, forKey: .reduceTransparency) ?? d.reduceTransparency
        increaseContrast = try c.decodeIfPresent(Bool.self, forKey: .increaseContrast) ?? d.increaseContrast
        followSystemAppearance = try c.decodeIfPresent(Bool.self, forKey: .followSystemAppearance) ?? d.followSystemAppearance
        iconStyle = try c.decodeIfPresent(DockIconStyle.self, forKey: .iconStyle) ?? d.iconStyle
        cornerStyle = try c.decodeIfPresent(DockCornerStyle.self, forKey: .cornerStyle) ?? d.cornerStyle
        widgetRowHeight = try c.decodeIfPresent(Double.self, forKey: .widgetRowHeight) ?? d.widgetRowHeight
    }
}
