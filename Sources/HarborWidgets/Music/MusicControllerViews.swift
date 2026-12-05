import SwiftUI
import HarborCore
import HarborSDK

/// One line of text that scrolls sideways when it doesn't fit (a track title),
/// pausing at the start of each pass. Static and truncated when `animates` is
/// false (paused music, dock hidden, Reduce Motion) or when the text fits.
struct MarqueeText: View {
    let text: String
    let font: Font
    let color: Color
    var animates: Bool
    /// Points per second.
    var speed: CGFloat = 26
    var gap: CGFloat = 32
    var pause: TimeInterval = 1.6

    @State private var textWidth: CGFloat = 0

    private var label: some View { Text(text).font(font).foregroundStyle(color).lineLimit(1) }

    var body: some View {
        label.hidden()                                   // sets the line height
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                GeometryReader { geo in
                    if animates && textWidth > geo.size.width + 1 {
                        scrolling(width: geo.size.width)
                    } else {
                        label.truncationMode(.tail).frame(width: geo.size.width, alignment: .leading)
                    }
                }
            }
            .background(alignment: .leading) {
                label.fixedSize().hidden()
                    .background(GeometryReader { g in Color.clear.preference(key: MarqueeWidthKey.self, value: g.size.width) })
            }
            .onPreferenceChange(MarqueeWidthKey.self) { w in MainActor.assumeIsolated { textWidth = w } }
            .accessibilityElement()
            .accessibilityLabel(text)
    }

    private func scrolling(width: CGFloat) -> some View {
        let cycle = textWidth + gap
        let period = Double(cycle / speed) + pause
        return TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
            let phase = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period)
            let x = phase < pause ? 0 : -CGFloat(phase - pause) * speed
            HStack(spacing: gap) { label.fixedSize(); label.fixedSize() }
                .offset(x: x)
                .frame(width: width, alignment: .leading)
                .clipped()
                // Soft edges so letters fade in and out instead of being cut.
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                                             .init(color: .black, location: 0.94), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
        }
    }
}

private struct MarqueeWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Round transport button for the music controller: filled circle, bold glyph.
/// `isOn` tints it with the accent (shuffle on); `isEnabled` false dims it
/// (a player that can't shuffle, such as most browser tabs).
struct ControllerButton: View {
    let systemName: String
    let label: String
    let size: CGFloat
    let palette: WidgetPalette
    var isOn = false
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.4, weight: .bold))
                .foregroundStyle(isOn ? Color.white : palette.fg)
                .frame(width: size, height: size)
                .background(Circle().fill(isOn ? palette.accent : palette.tile))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "on" : "")
    }
}
