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

    static let orange = Color(red: 1, green: 0.584, blue: 0)            // #FF9500 (seconds hand)
    static let timerOrange = Color(red: 1, green: 0.624, blue: 0.039)   // #FF9F0A
    static let red = Color(red: 1, green: 0.231, blue: 0.188)           // #FF3B30
    static let blue = Color(red: 0.039, green: 0.518, blue: 1)          // #0A84FF
    static let green = Color(red: 0.188, green: 0.82, blue: 0.345)      // #30D158
    static let pink = Color(red: 1, green: 0.216, blue: 0.373)          // #FF375F
    static let crab = Color(red: 1, green: 0.353, blue: 0.235)          // #FF5A3C
}

/// Lays widget content out in the design's reference coordinate space (80 pt
/// tall; S/M/L = 80/172/264 pt wide) and scales it to the dock's actual unit,
/// so every widget matches the canvas at any icon size.
struct WidgetCanvas<Content: View>: View {
    @Environment(\.harborWidget) private var info
    private let content: (CGSize) -> Content

    static var referenceHeight: CGFloat { 80 }

    init(@ViewBuilder content: @escaping (CGSize) -> Content) { self.content = content }

    var body: some View {
        let actualW = CGFloat(info.metrics.width)
        let actualH = CGFloat(info.metrics.height)
        let s = max(0.01, actualH / Self.referenceHeight)
        let refSize = CGSize(width: actualW / s, height: Self.referenceHeight)
        content(refSize)
            .frame(width: refSize.width, height: refSize.height)
            .scaleEffect(s, anchor: .topLeading)
            .frame(width: actualW, height: actualH, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: CGFloat(info.metrics.cornerRadius), style: .continuous))
            // We apply the design's own insets, so ask the host not to pad.
            .widgetContentMarginsDisabled()
    }
}

/// A circular progress ring (Apple Fitness style).
struct RingGauge: View {
    var progress: Double
    var color: Color
    var track: Color
    var lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(progress.clamped(to: 0...1)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(lineWidth / 2)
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
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(color).frame(width: max(height, geo.size.width * CGFloat(progress.clamped(to: 0...1))))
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

/// Small rounded button used inside widgets.
struct WidgetPillButton: View {
    var title: String
    var foreground: Color
    var background: Color
    var height: CGFloat = 22
    var fontSize: CGFloat = 10.5
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundStyle(foreground)
                .padding(.horizontal, 10)
                .frame(height: height)
                .background(Capsule().fill(background))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Circular icon button (play/pause, skip).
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
}

extension Font {
    /// SF Pro Rounded at a reference size.
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: .rounded) }
    static func pro(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font { .system(size: size, weight: weight) }
}
