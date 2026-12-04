import SwiftUI
import HarborCore
import HarborSDK

/// `focus.timer`: ring with time left; M adds Start/Pause; L adds session dots and Reset.
struct FocusTimerWidget: View {
    @ObservedObject var model: FocusTimerModel
    @Environment(\.harborWidget) private var info

    var body: some View {
        let palette = WidgetPalette(info)
        let timer = model.timer
        let remaining = model.remaining
        let ringColor = timer.phase.isBreak ? WidgetPalette.green : WidgetPalette.timerOrange
        WidgetCanvas { _ in
            HStack(spacing: 10) {
                Button { model.toggle() } label: {
                    ZStack {
                        RingGauge(progress: model.fractionRemaining, color: ringColor, track: palette.track, lineWidth: 6)
                        VStack(spacing: 0) {
                            Text(WidgetFormat.duration(remaining)).font(.rounded(14, .bold)).monospacedDigit()
                            Text(timer.phase.isBreak ? "BREAK" : "FOCUS").font(.pro(8, .bold)).tracking(0.5).foregroundStyle(palette.fg2)
                        }
                    }
                    .frame(width: 62, height: 62)
                    .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(timer.isRunning ? "Pause focus timer" : "Start focus timer")

                if info.size != .small {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(timer.phase == .focus ? "Deep work" : timer.phase.title).font(.pro(13, .semibold)).lineLimit(1)
                        Text(subtitle(timer, remaining)).font(.pro(10.5)).foregroundStyle(palette.fg2).lineLimit(1)
                        Button { model.toggle() } label: {
                            Text(timer.isRunning ? "Pause" : (timer.remaining(at: model.now) < timer.phaseDuration ? "Resume" : "Start"))
                                .font(.pro(11.5, .semibold))
                                .foregroundStyle(Color(red: 0.11, green: 0.11, blue: 0.12))
                                .padding(.horizontal, 12).frame(height: 24)
                                .background(Capsule().fill(ringColor))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 3)
                    }
                }
                if info.size == .large {
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 6) {
                        HStack(spacing: 4) {
                            ForEach(0..<timer.configuration.sessionsBeforeLongBreak, id: \.self) { i in
                                sessionDot(index: i, timer: timer, palette: palette)
                            }
                        }
                        Text("Session \(timer.sessionNumber) of \(timer.configuration.sessionsBeforeLongBreak)")
                            .font(.pro(10)).foregroundStyle(palette.fg2).lineLimit(1)
                        HStack(spacing: 4) {
                            WidgetPillButton(title: "Skip", foreground: palette.fg, background: palette.tile) { model.skip() }
                            WidgetPillButton(title: "Reset", foreground: palette.fg, background: palette.tile) { model.reset() }
                        }
                    }
                    .padding(.trailing, 2)
                }
            }
            .foregroundStyle(palette.fg)
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: info.size == .small ? .center : .leading)
        }
        .accessibilityElement(children: .contain)
        .accessibilityValue(Text("\(timer.phase.title), \(WidgetFormat.duration(remaining)) left"))
        .widgetPhase(.ready)
    }

    private func subtitle(_ t: FocusTimer, _ remaining: TimeInterval) -> String {
        if t.isRunning { return "Ends in \(Int((remaining / 60).rounded(.up))) min" }
        return "\(Int(t.phaseDuration / 60)) min · " + (remaining < t.phaseDuration ? "Paused" : "Ready")
    }

    @ViewBuilder
    private func sessionDot(index i: Int, timer: FocusTimer, palette: WidgetPalette) -> some View {
        let done = i < timer.completedInCycle
        let current = i == timer.completedInCycle && timer.phase == .focus
        Circle()
            .fill(done ? WidgetPalette.timerOrange : palette.track)
            .overlay(Circle().strokeBorder(WidgetPalette.timerOrange, lineWidth: current ? 1.5 : 0))
            .frame(width: 8, height: 8)
    }
}
