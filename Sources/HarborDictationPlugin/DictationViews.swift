import SwiftUI
import HarborCore
import HarborSDK

/// The Dictation widget: transparent (no tile, straight on the dock's glass), so
/// while you talk the dock just shows a listening icon and the time. Small while
/// it rests, Large on hover. Each state has its own shape and word, never colour alone.
struct DictationWidgetView: View {
    @ObservedObject var controller: DictationController
    @Environment(\.harborWidget) private var render

    private var s: CGFloat { render.scale }
    private var dark: Bool { render.tone != .light }
    private var phase: DictationController.Phase { controller.phase }

    var body: some View {
        content
            .padding(.horizontal, render.size == .small ? 0 : CGFloat(render.metrics.padding) * 0.8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .foregroundStyle(render.primary)
            .widgetContentMarginsDisabled()
            .widgetBackgroundHidden()
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Dictation"))
            .accessibilityValue(Text(accessibilityValue))
            .widgetPhase(.ready)
    }

    @ViewBuilder private var content: some View {
        if render.size == .small { small } else { large }
    }

    // MARK: Small (80 pt): bars + time, spinner + "Writing", check + "Pasted"…

    private var small: some View {
        VStack(spacing: 6 * s) {
            switch phase {
            case .starting, .listening:
                LevelBars(levels: controller.levels, count: 5, color: style.hue, maxHeight: 26 * s, barWidth: 4.5 * s, spacing: 3 * s,
                          reduceMotion: render.reduceMotion)
                HStack(spacing: 4 * s) {
                    RecordingDot(color: style.hue, size: 6 * s, reduceMotion: render.reduceMotion)
                    ElapsedText(phase: phase).font(.system(size: 14 * s, weight: .semibold)).monospacedDigit()
                }
            default:
                PhaseIcon(phase: phase, color: style.hue, size: 24 * s, reduceMotion: render.reduceMotion)
                Text(shortTitle).font(.system(size: 12 * s, weight: .semibold)).foregroundStyle(style.text).lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(.horizontal, 4 * s)
    }

    // MARK: Large (hover): stop, title + time, level, detail, cancel

    private var large: some View {
        HStack(spacing: 10 * s) {
            leadingButton
            VStack(alignment: .leading, spacing: 3 * s) {
                HStack(alignment: .firstTextBaseline, spacing: 6 * s) {
                    Text(title).font(.system(size: 13 * s, weight: .semibold)).lineLimit(1)
                    if case .listening = phase {
                        ElapsedText(phase: phase).font(.system(size: 13 * s, weight: .medium)).monospacedDigit().foregroundStyle(style.text)
                    }
                }
                if isListening {
                    LevelBars(levels: controller.levels, count: 14, color: style.hue, maxHeight: 16 * s, barWidth: 3 * s, spacing: 2 * s,
                              reduceMotion: render.reduceMotion)
                }
                Text(detail).font(.system(size: 10.5 * s)).foregroundStyle(render.secondary).lineLimit(isListening ? 1 : 2)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsCancel {
                Button { controller.cancel() } label: {
                    Image(systemName: "xmark").font(.system(size: 11 * s, weight: .bold))
                        .frame(width: 28 * s, height: 28 * s)
                        .background(Circle().fill(render.primary.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(isListening ? "Cancel dictation" : "Dismiss"))
                .help(isListening ? "Cancel (Esc)" : "Dismiss")
            }
        }
    }

    @ViewBuilder private var leadingButton: some View {
        if isListening {
            Button { controller.toggle() } label: {
                RoundedRectangle(cornerRadius: 3 * s).fill(Color.white).frame(width: 13 * s, height: 13 * s)
                    .frame(width: 44 * s, height: 44 * s)
                    .background(Circle().fill(style.hue))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Stop and paste"))
            .help("Stop and paste (\(controller.shortcutName))")
        } else {
            Button { controller.toggle() } label: {
                PhaseIcon(phase: phase, color: style.hue, size: 22 * s, reduceMotion: render.reduceMotion)
                    .frame(width: 44 * s, height: 44 * s)
                    .background(Circle().fill(render.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .disabled(phase == .transcribing)
            .accessibilityLabel(Text(leadingLabel))
        }
    }

    // MARK: Words

    private var isListening: Bool {
        switch phase { case .starting, .listening: return true; default: return false }
    }

    private var showsCancel: Bool {
        switch phase { case .starting, .listening, .attention: return true; default: return false }
    }

    private var title: String {
        switch phase {
        case .idle: return "Dictation"
        case .starting: return "Starting…"
        case .listening: return "Listening"
        case .transcribing: return "Writing"
        case .pasted: return "Pasted"
        case .attention(let p): return p.title
        }
    }

    private var shortTitle: String {
        switch phase {
        case .idle: return controller.shortcutName.replacingOccurrences(of: " left", with: "")
        case .transcribing: return "Writing"
        case .pasted: return "Pasted"
        case .attention(let p): return p.shortTitle
        default: return ""
        }
    }

    private var detail: String {
        switch phase {
        case .idle: return "Press \(controller.shortcutName) or click to talk"
        case .starting, .listening:
            if let live = controller.liveText, !live.isEmpty { return "“\(live)”" }
            return [controller.deviceName, "\(controller.shortcutName) stops and pastes"].compactMap { $0 }.joined(separator: " · ")
        case .transcribing: return "On this Mac · nothing leaves it"
        case .pasted(let text): return "“\(text)”"
        case .attention(let p): return p.detail
        }
    }

    private var leadingLabel: String {
        switch phase {
        case .idle, .pasted: return "Start dictation"
        case .attention: return "Fix: \(title)"
        default: return title
        }
    }

    private var accessibilityValue: String {
        switch phase {
        case .listening, .starting: return "Listening. \(detail)"
        default: return "\(title). \(detail)"
        }
    }

    // MARK: Colours (legible on Light, Dark and Glass tones)

    private struct Style { var hue: Color; var text: Color }

    private var style: Style {
        switch phase {
        case .idle:
            return Style(hue: render.primary, text: render.secondary)
        case .starting, .listening:
            let red = dark ? Color(red: 1, green: 0.27, blue: 0.23) : Color(red: 1, green: 0.23, blue: 0.19)
            return Style(hue: red, text: dark ? Color(red: 1, green: 0.62, blue: 0.59) : Color(red: 0.84, green: 0, blue: 0.08))
        case .transcribing:
            let blue = Color(red: 0.04, green: 0.52, blue: 1)
            return Style(hue: blue, text: dark ? Color(red: 0.39, green: 0.71, blue: 1) : Color(red: 0, green: 0.35, blue: 0.82))
        case .pasted:
            let green = dark ? Color(red: 0.19, green: 0.82, blue: 0.35) : Color(red: 0.14, green: 0.54, blue: 0.24)
            return Style(hue: green, text: green)
        case .attention:
            let orange = dark ? Color(red: 1, green: 0.62, blue: 0.04) : Color(red: 0.79, green: 0.2, blue: 0)
            return Style(hue: orange, text: orange)
        }
    }
}

/// A small red dot that breathes while the microphone is live.
private struct RecordingDot: View {
    let color: Color
    let size: CGFloat
    let reduceMotion: Bool
    @State private var dim = false

    var body: some View {
        Circle().fill(color).frame(width: size, height: size)
            .opacity(dim ? 0.35 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { dim = true }
            }
            .accessibilityHidden(true)
    }
}

/// Elapsed recording time, ticking once a second.
private struct ElapsedText: View {
    let phase: DictationController.Phase
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Text(Self.format(phase, now: context.date))
        }
    }
    static func format(_ phase: DictationController.Phase, now: Date) -> String {
        guard case .listening(let since) = phase else { return "0:00" }
        let t = max(0, Int(now.timeIntervalSince(since)))
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// Live microphone level: the most recent readings, spread across the bars.
private struct LevelBars: View {
    let levels: [Float]
    let count: Int
    let color: Color
    let maxHeight: CGFloat
    let barWidth: CGFloat
    let spacing: CGFloat
    let reduceMotion: Bool

    var body: some View {
        HStack(alignment: .center, spacing: spacing) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(color).frame(width: barWidth, height: height(i))
            }
        }
        .frame(height: maxHeight)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: levels)
        .accessibilityHidden(true)
    }

    private func height(_ i: Int) -> CGFloat {
        // Reduce Motion: one steady height that still says "live".
        if reduceMotion { return maxHeight * 0.5 }
        let step = max(1, levels.count / count)
        let index = max(0, levels.count - 1 - (count - 1 - i) * step)
        let v = levels.indices.contains(index) ? CGFloat(levels[index]) : 0
        return max(barWidth, maxHeight * (0.18 + 0.82 * v))
    }
}

/// The symbol for a state that isn't listening.
private struct PhaseIcon: View {
    let phase: DictationController.Phase
    let color: Color
    let size: CGFloat
    let reduceMotion: Bool
    @State private var spin = false

    var body: some View {
        Group {
            switch phase {
            case .transcribing:
                Circle().trim(from: 0, to: 0.72)
                    .stroke(color, style: StrokeStyle(lineWidth: size * 0.13, lineCap: .round))
                    .frame(width: size * 0.82, height: size * 0.82)
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { spin = true }
                    }
            case .pasted:
                Image(systemName: "checkmark").font(.system(size: size * 0.82, weight: .bold)).foregroundStyle(color)
            case .attention:
                Image(systemName: "mic.slash").font(.system(size: size * 0.8, weight: .semibold)).foregroundStyle(color)
            default:
                Image(systemName: "mic.fill").font(.system(size: size * 0.8, weight: .semibold)).foregroundStyle(color)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
