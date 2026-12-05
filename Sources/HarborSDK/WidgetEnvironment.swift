#if canImport(SwiftUI)
import SwiftUI
import HarborCore

/// Rendering facts the host puts in the SwiftUI environment of every widget.
public struct WidgetRenderInfo: Equatable {
    public var size: WidgetSize
    public var metrics: WidgetMetrics
    /// Resolved tone (never `.automatic`).
    public var tone: WidgetTone
    public var accent: RGBAColor
    public var isEditing: Bool
    public var isPlaceholder: Bool
    public var reduceMotion: Bool

    public init(size: WidgetSize, metrics: WidgetMetrics, tone: WidgetTone, accent: RGBAColor, isEditing: Bool = false, isPlaceholder: Bool = false, reduceMotion: Bool = false) {
        self.size = size; self.metrics = metrics; self.tone = tone; self.accent = accent
        self.isEditing = isEditing; self.isPlaceholder = isPlaceholder; self.reduceMotion = reduceMotion
    }

    public static let preview = WidgetRenderInfo(size: .small, metrics: WidgetMetrics(unit: 72, size: .small, gap: 10), tone: .light, accent: .systemBlue)

    /// Primary text colour for the tone.
    public var primary: Color {
        switch tone { case .dark, .glass, .colorful: return .white; default: return Color(red: 0.11, green: 0.11, blue: 0.12) }
    }
    /// Secondary text colour for the tone.
    public var secondary: Color {
        switch tone {
        case .dark: return Color(red: 0.92, green: 0.92, blue: 0.96).opacity(0.6)
        case .glass, .colorful: return Color.white.opacity(0.72)
        // 75 %: at 60 % it was 3.3:1 on the Light tone (`WidgetToneLegibility.texts`).
        default: return Color(red: 0.24, green: 0.24, blue: 0.26).opacity(0.75)
        }
    }
    public var accentColor: Color { Color(rgba: accent) }
    /// Scale factor relative to the 72pt reference unit the built-ins are designed at.
    public var scale: CGFloat { CGFloat(metrics.unit / 72.0) }
}

private struct WidgetRenderInfoKey: EnvironmentKey {
    static let defaultValue = WidgetRenderInfo.preview
}

private struct TopperScaleKey: EnvironmentKey { static let defaultValue: CGFloat = 1 }

public extension EnvironmentValues {
    /// For `makeTileTopper` views: dock icon size ÷ 46 pt (the size toppers are designed at).
    var harborTopperScale: CGFloat {
        get { self[TopperScaleKey.self] }
        set { self[TopperScaleKey.self] = newValue }
    }

    var harborWidget: WidgetRenderInfo {
        get { self[WidgetRenderInfoKey.self] }
        set { self[WidgetRenderInfoKey.self] = newValue }
    }
}

/// Widgets report their lifecycle phase through this preference; the host
/// shows a placeholder shimmer, an empty message or an error card accordingly.
public struct WidgetPhasePreferenceKey: PreferenceKey {
    public static let defaultValue: WidgetPhase = .ready
    public static func reduce(value: inout WidgetPhase, nextValue: () -> WidgetPhase) {
        let next = nextValue()
        if next != .ready { value = next }
    }
}

public extension View {
    /// Reports the widget's phase (placeholder, loading, ready, empty, error) to the host.
    func widgetPhase(_ phase: WidgetPhase) -> some View {
        preference(key: WidgetPhasePreferenceKey.self, value: phase)
    }
}

public extension Color {
    init(rgba c: RGBAColor) { self.init(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: c.alpha) }
}

public extension Font {
    /// SF Pro Rounded at a size scaled to the widget unit.
    static func widgetRounded(_ size: CGFloat, weight: Font.Weight = .semibold, scale: CGFloat = 1) -> Font {
        .system(size: size * scale, weight: weight, design: .rounded)
    }
    static func widgetText(_ size: CGFloat, weight: Font.Weight = .medium, scale: CGFloat = 1) -> Font {
        .system(size: size * scale, weight: weight, design: .default)
    }
}
#endif
