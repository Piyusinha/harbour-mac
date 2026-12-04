import SwiftUI
import HarborCore
import HarborSDK

/// Background for a widget tile per tone (WidgetKit-style container background).
public struct WidgetToneBackground: View {
    public var tone: WidgetTone
    public var accent: RGBAColor
    public var cornerRadius: CGFloat

    public init(tone: WidgetTone, accent: RGBAColor, cornerRadius: CGFloat) {
        self.tone = tone; self.accent = accent; self.cornerRadius = cornerRadius
    }

    @Environment(\.harborAccessibility) private var options
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: cornerRadius, style: .continuous) }

    public var body: some View {
        ZStack {
            switch tone {
            case .light, .automatic:
                // Opaque (`WidgetToneLegibility.lightToneBottom`): a dark dock
                // showing through would pull the grey secondary text under 4.5:1.
                shape.fill(LinearGradient(colors: [Color.white, Color(rgba: WidgetToneLegibility.lightToneBottom)],
                                          startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5)
            case .dark:
                shape.fill(LinearGradient(colors: [Color(red: 0.17, green: 0.17, blue: 0.19), Color(red: 0.11, green: 0.11, blue: 0.12)],
                                          startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5)
            case .glass where options.reduceTransparency || systemReduceTransparency:
                // Solid, like the slab: the dark tone's surface under the same white text.
                shape.fill(Color(red: 0.17, green: 0.17, blue: 0.19))
                shape.strokeBorder(Color.white.opacity(options.increaseContrast ? 0.6 : 0.2), lineWidth: options.increaseContrast ? 1 : 0.5)
            case .glass:
                shape.fill(Color.white.opacity(0.16))
                shape.fill(LinearGradient(stops: [.init(color: .white.opacity(0.22), location: 0), .init(color: .white.opacity(0), location: 0.5)],
                                          startPoint: .top, endPoint: .bottom))
                // Smoke over the glass keeps the white text at 4.5:1 even over a
                // white wallpaper (`WidgetToneLegibility.glassScrimOpacity`); over
                // a dark wallpaper it is barely visible.
                shape.fill(Color.black.opacity(WidgetToneLegibility.glassScrimOpacity))
                shape.strokeBorder(Color.white.opacity(0.45), lineWidth: 0.75)
            case .colorful:
                // Darkened just enough for white text (light accents such as yellow).
                let (top, bottom) = WidgetToneLegibility.colorfulStops(accent: accent)
                shape.fill(LinearGradient(colors: [Color(rgba: top), Color(rgba: bottom)], startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5)
            }
        }
        .shadow(color: Color.black.opacity(tone == .glass ? 0 : 0.12), radius: 3, x: 0, y: 1)
        .accessibilityHidden(true)
    }
}
