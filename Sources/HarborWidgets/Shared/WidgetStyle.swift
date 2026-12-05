import SwiftUI
import HarborCore
import HarborSDK

/// Colours for widget content per tone, taken from the approved design canvas
/// (Widget.dc.html TONES table). Backgrounds are drawn by the host.
struct WidgetPalette {
    let fg: Color
    let fg2: Color
    let track: Color
    let tile: Color
    let faceBackground: Color
    let faceRim: Color
    let faceTick: Color
    let faceHand: Color
    let sand: Color
    let accent: Color

    init(_ info: WidgetRenderInfo) {
        accent = info.accentColor
        switch info.tone {
        case .dark:
            fg = .white
            fg2 = Color(red: 235 / 255, green: 235 / 255, blue: 245 / 255).opacity(0.64)
            track = Color.white.opacity(0.15)
            tile = Color.white.opacity(0.09)
            faceBackground = Color(red: 0.043, green: 0.043, blue: 0.047)
            faceRim = Color.white.opacity(0.16)
            faceTick = .white; faceHand = .white
            sand = Color(red: 0.23, green: 0.20, blue: 0.15)
        case .glass, .colorful:
            fg = .white
            fg2 = Color.white.opacity(0.8)
            track = Color.white.opacity(0.26)
            tile = Color.white.opacity(0.16)
            faceBackground = Color.white.opacity(0.92)
            faceRim = Color.white.opacity(0.6)
            faceTick = Color(red: 0.11, green: 0.11, blue: 0.12); faceHand = faceTick
            sand = Color(red: 1, green: 0.925, blue: 0.77).opacity(0.38)
        case .light, .automatic:
            fg = Color(red: 0.11, green: 0.11, blue: 0.12)
            fg2 = Color(red: 0.424, green: 0.424, blue: 0.44)
            track = Color.black.opacity(0.09)
            tile = Color.black.opacity(0.055)
            faceBackground = .white
            faceRim = Color.black.opacity(0.1)
            faceTick = fg; faceHand = fg
            sand = Color(red: 0.965, green: 0.89, blue: 0.737)
        }
    }

    // Shared system colours come from `RGBAColor` (HarborCore) so every module uses one value;
    // the light-mode variants below (#FF9500, #FF3B30) and the crab are widget-specific.
    static let orangeRGBA = RGBAColor(red: 1, green: 0.584, blue: 0)    // #FF9500
    static let redRGBA = RGBAColor(red: 1, green: 0.231, blue: 0.188)   // #FF3B30
    static let orange = Color(rgba: orangeRGBA)                         // seconds hand (a shape, not text)
    static let timerOrange = Color(rgba: .systemOrange)                // #FF9F0A
    static let red = Color(rgba: redRGBA)
    /// Red behind white text (the calendar's "today" circle), darkened to 4.5:1.
    static let redFill = Color(rgba: ContrastMath.legibleFill(redRGBA))
    static let blue = Color(rgba: .systemBlue)                         // #0A84FF
    static let green = Color(rgba: .systemGreen)                       // #30D158
    static let pink = Color(rgba: .systemPink)                         // #FF375F
    static let crab = Color(red: 1, green: 0.353, blue: 0.235)          // #FF5A3C

    /// A coloured text label (`WidgetToneLegibility.accentText`) adjusted just
    /// enough to read at 4.5:1 on the widget's tone. Cached: the solver sweeps
    /// backdrops and the clock asks every second.
    static func legibleAccent(_ color: RGBAColor, _ info: WidgetRenderInfo) -> Color {
        let key = "\(color.hexString)|\(info.tone.rawValue)|\(info.tone == .colorful ? info.accent.hexString : "")"
        let rgba = LegibleAccentCache.shared.value(for: key) {
            WidgetToneLegibility.accentText(color, tone: info.tone, accent: info.accent)
        }
        return Color(rgba: rgba)
    }
}

/// Memo for `WidgetPalette.legibleAccent` (a handful of tone × colour pairs).
private final class LegibleAccentCache: @unchecked Sendable {
    static let shared = LegibleAccentCache()
    private let lock = NSLock()
    private var values: [String: RGBAColor] = [:]

    func value(for key: String, compute: () -> RGBAColor) -> RGBAColor {
        lock.lock(); defer { lock.unlock() }
        if let hit = values[key] { return hit }
        let v = compute()
        values[key] = v
        return v
    }
}

/// Converts canvas measurements (drawn at an 80 pt unit) into points at the
/// dock's actual unit. Derived from `WidgetRenderInfo.scale`, so text is laid
/// out at its final size (crisp) instead of being scaled as a bitmap.
struct DesignScale {
    let k: CGFloat

    init(_ info: WidgetRenderInfo) {
        k = CGFloat(WidgetDesign.designScale(renderScale: Double(info.scale)))
    }

    /// A canvas length in points.
    func callAsFunction(_ value: CGFloat) -> CGFloat { value * k }

    /// SF Pro at a canvas size.
    func pro(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font.widgetText(size, weight: weight, scale: k)
    }

    /// SF Pro Rounded at a canvas size.
    func rounded(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        Font.widgetRounded(size, weight: weight, scale: k)
    }

    /// CSS `letter-spacing` (em) for a canvas font size, in points.
    func tracking(_ em: CGFloat, size: CGFloat) -> CGFloat {
        CGFloat(WidgetDesign.tracking(em: Double(em), fontSize: Double(size))) * k
    }
}

/// The widget's tile: actual size, clipped to the host's corner radius. The
/// design has its own insets, so it asks the host not to pad. The content
/// closure gets the size in points; use `DesignScale` for canvas lengths.
struct WidgetCanvas<Content: View>: View {
    @Environment(\.harborWidget) private var info
    private let content: (CGSize) -> Content

    init(@ViewBuilder content: @escaping (CGSize) -> Content) { self.content = content }

    var body: some View {
        let w = CGFloat(info.metrics.width)
        let h = CGFloat(info.metrics.height)
        let radius = CGFloat(info.metrics.cornerRadius)
        content(CGSize(width: w, height: h))
            .frame(width: w, height: h, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .widgetContentMarginsDisabled()
    }
}

/// A circular progress ring drawn like the canvas's SVG gauges: a 40-unit
/// viewBox, r = 16, round caps, starting at 12 o'clock.
struct RingGauge: View {
    var progress: Double
    var color: Color
    var track: Color
    /// Box size in points (62 or 42 canvas points, already scaled).
    var diameter: CGFloat
    /// Stroke width in viewBox units (4 for big rings, 4.5 for the small ones).
    var viewBoxStroke: CGFloat = 4

    var body: some View {
        let ring = WidgetDesign.Ring(box: Double(diameter), viewBoxStroke: Double(viewBoxStroke))
        let pathD = CGFloat(ring.pathDiameter)
        let lineWidth = CGFloat(ring.lineWidth)
        let trimmed = CGFloat(progress.clamped(to: 0...1))
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: trimmed)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(trimmed > 0 ? 1 : 0)
        }
        .frame(width: pathD, height: pathD)
        .frame(width: diameter, height: diameter)
    }
}

/// A thin horizontal progress bar.
struct BarGauge: View {
    var progress: Double
    var color: Color
    var track: Color
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            let fill = max(height, geo.size.width * CGFloat(progress.clamped(to: 0...1)))
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(color).frame(width: fill)
                    .opacity(progress > 0 ? 1 : 0)
            }
        }
        .frame(height: height)
    }
}

/// Minimal sparkline for recent samples (values are normalised to the peak).
struct Sparkline: View {
    var values: [Double]
    var color: Color
    var maxValue: Double? = nil

    var body: some View {
        GeometryReader { geo in
            let peak = max(maxValue ?? (values.max() ?? 1), 0.0001)
            let pts: [CGPoint] = values.enumerated().map { i, v in
                let x = values.count > 1 ? geo.size.width * CGFloat(i) / CGFloat(values.count - 1) : geo.size.width
                return CGPoint(x: x, y: geo.size.height * (1 - CGFloat(min(v / peak, 1))))
            }
            ZStack {
                Path { p in
                    guard let first = pts.first else { return }
                    p.move(to: CGPoint(x: first.x, y: geo.size.height))
                    pts.forEach { p.addLine(to: $0) }
                    p.addLine(to: CGPoint(x: pts.last?.x ?? 0, y: geo.size.height))
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                Path { p in
                    guard let first = pts.first else { return }
                    p.move(to: first)
                    pts.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

/// Small rounded button used inside widgets (canvas: 22 pt tall, 10 pt
/// horizontal padding, 10.5 pt semibold). Pass already-scaled values.
struct WidgetPillButton: View {
    var title: String
    var foreground: Color
    var background: Color
    var height: CGFloat = 22
    var font: Font = .system(size: 10.5, weight: .semibold)
    var horizontalPadding: CGFloat = 10
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(font)
                .foregroundStyle(foreground)
                .lineLimit(1)
                .padding(.horizontal, horizontalPadding)
                .frame(height: height)
                .background(Capsule().fill(background))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Circular icon button (play/pause). Pass already-scaled values.
struct WidgetIconButton: View {
    var systemName: String
    var label: String
    var size: CGFloat
    var iconSize: CGFloat
    var foreground: Color
    var background: Color
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .bold))
                .foregroundStyle(foreground)
                .frame(width: size, height: size)
                .background(Circle().fill(background))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// Main actor: `configuration(_:)` reads the main-actor `ExtensionContext`.
@MainActor
extension WidgetContext {
    func string(_ key: String) -> String? { configuration(key)?.stringValue }
    func bool(_ key: String) -> Bool? { configuration(key)?.boolValue }
    func double(_ key: String) -> Double? { configuration(key)?.doubleValue }

    /// Built-in widget settings for this instance: its own configuration over the
    /// extension-wide settings over the manifest defaults.
    var builtinSettings: BuiltinWidgetSettings {
        BuiltinWidgetSettings(instance: instance.configuration,
                              extensionWide: BuiltinWidgetsExtension.extensionWideSettings(extensionContext))
    }
}
