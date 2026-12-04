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
    /// Follow the wallpaper's dominant colour for Tinted (future: wallpaper tint).
    public var matchWallpaperTint: Bool
    public var reduceTransparency: Bool

    public init(material: DockMaterial = .light, tint: RGBAColor = .systemBlue, glassOpacity: Double = 1,
                iconSize: Double = 60, magnification: MagnificationLevel = .large, widgetTone: WidgetTone = .automatic,
                runningIndicator: RunningIndicatorStyle = .dot, showLabelsOnHover: Bool = true, showBadges: Bool = true,
                showDividers: Bool = true, matchWallpaperTint: Bool = false, reduceTransparency: Bool = false) {
        self.material = material; self.tint = tint; self.glassOpacity = glassOpacity
        self.iconSize = iconSize; self.magnification = magnification; self.widgetTone = widgetTone
        self.runningIndicator = runningIndicator; self.showLabelsOnHover = showLabelsOnHover
        self.showBadges = showBadges; self.showDividers = showDividers
        self.matchWallpaperTint = matchWallpaperTint; self.reduceTransparency = reduceTransparency
    }

    public static let iconSizeRange: ClosedRange<Double> = 32...112
    public static let `default` = DockAppearance()
}
